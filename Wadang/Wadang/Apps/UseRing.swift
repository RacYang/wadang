import Foundation

/// Where the power or the CPU goes, dealt out in ticks at the true scale of the whole Mac: the apps
/// using the most each take a run of ticks in proportion to their share of the Mac's total, at least
/// one tick each, one empty tick between runs; the rest (root and system processes, apps too small to
/// show, and for power the screen, graphics and memory) takes a run at the far end. Apps' CPU power is
/// usually a few percent of the whole, so on a quiet Mac the apps are a few ticks and most of it is the rest.
nonisolated struct UseRing: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        /// The app this run belongs to; nil for the rest.
        let group: AppGroup?
        /// In watts, or in percent of the Mac's CPU.
        let amount: Double
        /// The first tick, counted from the scale's 0% end, and how many ticks.
        let start: Int
        let count: Int
    }

    static let shownApps = 3
    /// Below this the rest is not worth a run of its own.
    static let restFloor = 0.05

    /// What the whole Mac uses.
    let load: Double
    let runs: [Run]

    /// `apps` highest first, as `AppUseMonitor` gives them. The apps' use is measured
    /// as it happens while the Mac's total is averaged and refreshed less often, so they can add
    /// up to more than the total for a moment: then there is no run for the rest and the
    /// apps share the scale.
    init(load: Double, apps: [(group: AppGroup, amount: Double)], ticks: Int) {
        self.load = load
        // The system's own processes have no app to show: they stay in the rest.
        let shown = apps.filter { $0.group != .system && $0.amount > 0 }.prefix(Self.shownApps)
        let appTotal = shown.reduce(0) { $0 + $1.amount }
        let rest = max(0, load - appTotal)
        var parts: [(AppGroup?, Double)] = shown.map { ($0.group, $0.amount) }
        if rest >= Self.restFloor || parts.isEmpty { parts.append((nil, rest)) }
        let whole = appTotal + (parts.last?.0 == nil ? rest : 0)
        let usable = ticks - (parts.count - 1)
        guard whole > 0, usable >= parts.count else {
            // Nothing measured yet: the whole scale is the rest.
            runs = [Run(group: nil, amount: rest, start: 0, count: ticks)]
            return
        }
        // Every part gets at least one tick; the last part takes what rounding leaves.
        var counts = parts.dropLast().map { max(1, Int(($0.1 / whole * Double(usable)).rounded())) }
        let left = usable - counts.reduce(0, +)
        if left < 1 {
            // Rounding gave the leading parts too much: take it back from the largest.
            var excess = 1 - left
            while excess > 0, let i = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[i] > 1 {
                counts[i] -= 1
                excess -= 1
            }
        }
        counts.append(usable - counts.reduce(0, +))
        var start = 0
        var runs: [Run] = []
        for (part, count) in zip(parts, counts) {
            runs.append(Run(group: part.0, amount: part.1, start: start, count: count))
            start += count + 1
        }
        self.runs = runs
    }
}
