import Foundation

/// What the battery has been doing, over several of the system's updates rather than at one moment.
nonisolated struct PowerTrend: Equatable, Sendable {
    /// Mean power in watts; into the battery, negative while it discharges.
    var battery: Double?
    var load: Double?
    var adapter: Double?
    /// The charge itself keeps going down.
    var isFalling = false
    /// The powers are means of whole updates, not the one moment a single update holds.
    var isMeasured = false
    var minutesToFull: Int?
}

/// Keeps the system's updates of the battery figures.
///
/// The system renews them once a minute, and when the percentage changes, with the powers of that one second: a burst of work in it
/// would stand for the whole minute. It also adds the powers up every second, and the difference of
/// those sums is what really went in and out. The raw capacity in mAh does not do for that: near
/// full it stays where it is, or even rises, while the battery gives 14 W for a minute.
nonisolated struct PowerHistory: Sendable {
    /// What the powers are averaged over, in seconds, and the least that counts as an average. Both
    /// are a little short of three minutes and of one: the updates come a second early or late.
    static let span = 170, shortest = 50
    /// Less than this out of the battery is neither charging nor draining.
    static let idleWatts = 1.0
    /// How far back the percentage is compared, and the gap after which earlier updates say nothing
    /// (the Mac slept), in seconds.
    static let memory = 1800, gap = 300

    private var updates: [BatteryReading] = []
    /// The update that was there when the plug changed: its powers are from before.
    private var stale: Int?
    private var isPlugged: Bool?

    mutating func add(_ reading: BatteryReading) {
        if let isPlugged, isPlugged != reading.externalConnected {
            stale = reading.updatedAt
            updates = []
        }
        isPlugged = reading.externalConnected
        guard let now = reading.updatedAt else {
            updates = [reading]
            return
        }
        guard now != stale, now != updates.last?.updatedAt else { return }
        if let last = updates.last?.updatedAt, !(0...Self.gap).contains(now - last) { updates = [] }
        updates.append(reading)
        updates.removeAll { now - ($0.updatedAt ?? now) > Self.memory }
    }

    var trend: PowerTrend {
        guard let last = updates.last else { return PowerTrend() }
        let end = updates.count - 1
        let toFull = updates.filter { age(of: $0) < Self.span }, known = toFull.compactMap(\.systemMinutesToFull).sorted()
        var trend = PowerTrend(battery: last.batteryWatts, load: last.systemLoadWatts, adapter: last.adapterInWatts,
                               // The middle one: after a burst of work the system's own estimate jumps too.
                               minutesToFull: known.count * 2 > toFull.count ? known[(known.count - 1) / 2] : nil)
        let whole = updates.lastIndex { age(of: $0) >= Self.span }, start = whole ?? 0
        guard age(of: updates[start]) >= Self.shortest, let battery = mean(\.battery, start, end) else { return trend }
        trend.battery = battery
        trend.load = mean(\.load, start, end) ?? trend.load
        trend.adapter = mean(\.adapter, start, end) ?? trend.adapter
        trend.isMeasured = true
        // Out in these three minutes and in the three before, and it shows: the percentage went down.
        if let whole, let earlier = updates.lastIndex(where: { age(of: $0) - age(of: updates[whole]) >= Self.span }), let before = mean(\.battery, earlier, whole) {
            trend.isFalling = battery <= -Self.idleWatts && before <= -Self.idleWatts && last.percent < updates.map(\.percent).max()!
        }
        return trend
    }

    /// Seconds before the last update.
    private func age(of update: BatteryReading) -> Int { (updates.last?.updatedAt ?? 0) - (update.updatedAt ?? 0) }

    private func mean(_ tally: KeyPath<BatteryReading, PowerTally?>, _ from: Int, _ to: Int) -> Double? {
        guard let start = updates[from][keyPath: tally], let end = updates[to][keyPath: tally] else { return nil }
        return end.mean(since: start)
    }
}
