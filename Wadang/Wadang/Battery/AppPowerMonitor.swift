import Foundation
import Observation

/// CPU power per app while the battery is in the middle of the open panel. Otherwise it stops and
/// costs nothing; once started, the first figures come after about a second. A sample reads every
/// process (a few milliseconds), so it runs off the main thread, away from the panel's animation.
@MainActor
@Observable
final class AppPowerMonitor {
    static let interval: TimeInterval = 2
    /// Below this an app is idle for the panel's purposes. Where the hardware reports no CPU
    /// energy every app reads zero, so nothing shows.
    nonisolated static let floor = 0.05

    private(set) var apps: [(group: AppGroup, watts: Double)] = []

    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var timer: Timer?
    /// Bumped on every start and stop, so a sample still in flight from an earlier opening is dropped.
    @ObservationIgnored private var generation = 0

    var isRunning: Bool { timer != nil }

    func start() {
        stop()
        apps = []
        sampler.reset()
        sample()
        // A quick second sample gives figures soon after opening; then the regular pace.
        let first = Timer(timeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sample()
                let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.sample() }
                }
                timer.tolerance = 0.5
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
        }
        RunLoop.main.add(first, forMode: .common)
        timer = first
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        generation += 1
    }

    private func sample() {
        let generation = generation
        sampler.sample { [weak self] result in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                self.apps = result
            }
        }
    }

    /// Owns the meter; touched only on its serial queue.
    nonisolated private final class Sampler: @unchecked Sendable {
        private let queue = DispatchQueue(label: "app.racoo.Wadang.appPower", qos: .utility)
        private var meter = AppEnergyMeter()

        func reset() {
            queue.async { self.meter.reset() }
        }

        func sample(done: @escaping @Sendable ([(group: AppGroup, watts: Double)]) -> Void) {
            queue.async {
                let time = ProcessInfo.processInfo.systemUptime
                let energy = ProcessEnergyReader.energy()
                var facts: [Int32: ProcessFacts?] = [:]
                let lookup: (Int32) -> ProcessFacts? = { pid in
                    if let known = facts[pid] { return known }
                    let read = ProcessEnergyReader.facts(of: pid)
                    facts[pid] = read
                    return read
                }
                var groups: [ProcessKey: AppGroup] = [:]
                for key in self.meter.ungrouped(energy.keys) {
                    groups[key] = AppGrouping.group(of: key.pid, facts: lookup)
                }
                self.meter.add(energy: energy, groups: groups, at: time)
                done(self.meter.watts(floor: AppPowerMonitor.floor))
            }
        }
    }
}
