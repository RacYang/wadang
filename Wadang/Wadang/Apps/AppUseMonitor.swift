import Foundation
import Observation

/// What each app uses, while the open panel shows it. Otherwise it stops and costs nothing; once
/// started, the memory comes at once and the CPU after about a second. A sample reads every process
/// (a few milliseconds), so it runs off the main thread.
@MainActor
@Observable
final class AppUseMonitor {
    static let interval: TimeInterval = 2

    /// Nil until the first sample.
    private(set) var use: AppUse?

    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var timer: Timer?
    /// Bumped on every start and stop, so a sample still in flight from an earlier opening is dropped.
    @ObservationIgnored private var generation = 0

    var isRunning: Bool {
        get { timer != nil }
        set {
            guard newValue != isRunning else { return }
            newValue ? start() : stop()
        }
    }

    private func start() {
        use = nil
        sampler.reset()
        sample()
        // A second one soon after, so the figures that need two come soon; then the regular pace.
        timer = .sampling(every: Self.interval) { [weak self] in self?.sample() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        generation += 1
    }

    private func sample() {
        let generation = generation
        sampler.sample { [weak self] result in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                var use = result
                for group in Set((use.cores.prefix(8) + use.watts.prefix(8) + use.bytes.prefix(8)).map(\.group)) { use.names[group] = AppLabel.name(group) }
                if use != self.use { self.use = use }
            }
        }
    }

    /// Owns the meter; touched only on its serial queue.
    nonisolated private final class Sampler: @unchecked Sendable {
        private let queue = DispatchQueue(label: "app.racoo.Wadang.appUse", qos: .utility)
        private var meter = AppUseMeter()

        func reset() {
            queue.async { self.meter.reset() }
        }

        func sample(done: @escaping @Sendable (AppUse) -> Void) {
            queue.async {
                let time = ProcessInfo.processInfo.systemUptime
                let uses = ProcessUseReader.uses()
                var facts: [Int32: ProcessFacts?] = [:]
                let lookup: (Int32) -> ProcessFacts? = { pid in
                    if let known = facts[pid] { return known }
                    let read = ProcessUseReader.facts(of: pid)
                    facts[pid] = read
                    return read
                }
                var groups: [ProcessKey: AppGroup] = [:]
                for key in self.meter.ungrouped(uses.keys) {
                    groups[key] = AppGrouping.group(of: key.pid, facts: lookup)
                }
                self.meter.add(uses, groups: groups, at: time)
                // An app under a twentieth of a watt is idle.
                done(AppUse(cores: self.meter.use(.cpu), watts: self.meter.use(.power, floor: 0.05), bytes: self.meter.memory()))
            }
        }
    }
}
