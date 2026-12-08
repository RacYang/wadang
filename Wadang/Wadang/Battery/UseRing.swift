import Foundation

/// The dial's ring turned from charge to where the power goes: the apps using the most each take
/// a run of lit ticks in proportion to their watts, one empty tick between runs, and the rest of
/// the Mac (screen, graphics, system, other apps) a dim run at the far end.
nonisolated struct UseRing: Equatable, Sendable {
    struct Run: Equatable, Sendable {
        /// The app this run belongs to; nil for the rest of the Mac.
        let group: AppGroup?
        let watts: Double
        /// The first tick, counted from the ring's 0% end, and how many ticks.
        let start: Int
        let count: Int
    }

    static let shownApps = 3
    static let smallestShare = 1.0 / 30
    /// Below this the rest is not worth a run of its own.
    static let restFloor = 0.05

    /// What the whole Mac uses, the figure in the middle.
    let load: Double
    let runs: [Run]

    /// `apps` highest first, as `AppPowerMonitor` gives them. The apps' CPU power is measured
    /// as it happens while the Mac's total is averaged and refreshed less often, so they can add
    /// up to more than the total for a moment: then the rest is nothing and the apps share the ring.
    init(load: Double, apps: [(group: AppGroup, watts: Double)], ticks: Int = 60) {
        self.load = load
        // An app under a thirtieth of the whole (two ticks) has no room for its label: it stays in the rest.
        let top = apps.prefix(Self.shownApps)
        let measured = max(load, top.reduce(0) { $0 + $1.watts })
        let shown = top.filter { measured > 0 && $0.watts / measured >= Self.smallestShare }
        let appTotal = shown.reduce(0) { $0 + $1.watts }
        let rest = max(0, load - appTotal)
        var parts: [(AppGroup?, Double)] = shown.map { ($0.group, $0.watts) }
        if rest >= Self.restFloor || parts.isEmpty { parts.append((nil, rest)) }
        let whole = appTotal + (parts.last?.0 == nil ? rest : 0)
        let usable = ticks - (parts.count - 1)
        guard whole > 0, usable >= parts.count else {
            // Nothing measured yet: the whole ring is the rest.
            runs = [Run(group: nil, watts: rest, start: 0, count: ticks)]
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
            runs.append(Run(group: part.0, watts: part.1, start: start, count: count))
            start += count + 1
        }
        self.runs = runs
    }
}
