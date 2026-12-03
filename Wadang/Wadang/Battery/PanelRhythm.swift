import Foundation

/// How the dial moves, worked out from the power figures. The only motion is the current, drawn
/// as two pulses that keep their own time: what the adapter supplies comes up the cable and
/// sweeps the whole ring, paced by the supply; what the Mac uses leaves down the use line, paced
/// by the use. On battery the battery itself feeds the Mac, so the use pulse sweeps the ring
/// before it leaves. Nothing moves for decoration and nothing breathes at rest.
/// Timing only; drawing is in BatteryPanel.swift.
nonisolated struct PanelRhythm: Equatable, Sendable {
    /// Seconds from one supply pulse to the next; nil when the adapter gives nothing.
    var supplyInterval: Double?
    /// Seconds from one use pulse to the next; nil when the Mac's use is unknown or nil.
    var useInterval: Double?
    /// Whether the use pulse starts in the ring: when nothing comes in, the battery is the source.
    var useSweepsRing: Bool

    init(status: BatteryStatus) {
        let supply = status.connected ? status.adapterWatts.flatMap { $0 >= 1 ? $0 : nil } : nil
        supplyInterval = supply.map(Self.interval)
        useInterval = status.loadWatts.flatMap { $0 >= 1 ? Self.interval($0) : nil }
        useSweepsRing = supply == nil
    }

    /// Points a second a pulse covers on average; a route takes at least `shortestTravel`.
    static let pace = 500.0
    static let shortestTravel = 0.7
    /// Seconds a lit spot takes to fade to a third once the pulse has passed it, so the whole ring
    /// is still glowing as the pulse leaves it.
    static let afterglow = 0.45

    /// Seconds a pulse takes over a route this many points long.
    static func travel(_ length: Double) -> Double {
        max(shortestTravel, length / pace)
    }

    /// One pulse every 3.9 seconds at 14W, 2.3 at 30W, 1.8 at 60W and up; 6 at the slowest.
    static func interval(_ watts: Double) -> Double {
        min(6, max(1.8, 1 + 40 / watts))
    }

    /// Seconds into its run at which the pulse reaches `fraction` of its route. It eases in and
    /// out, gathering at the start, rushing through the middle and slowing at the end: the
    /// inverse of smoothstep.
    static func arrival(_ fraction: Double, travel: Double) -> Double {
        let x = min(1, max(0, fraction))
        return travel * (0.5 - sin(asin(1 - 2 * x) / 3))
    }

    /// How brightly the spot at `fraction` of the route glows `age` seconds after its pulse set
    /// off, 0 to 1: full as the pulse reaches it, fading after, with a short soft edge ahead.
    static func glow(at fraction: Double, age: Double, travel: Double) -> Double {
        let since = age - arrival(fraction, travel: travel)
        return since >= 0 ? exp(-since / afterglow) : exp(-pow(since / 0.05, 2))
    }
}

/// When one stream's pulses set off. Each pulse runs its whole route once it has left; the watts
/// only decide when the next one leaves, counted from the last, so a change in power never moves
/// or restarts a pulse on its way. The first leaves as soon as the card shows.
nonisolated struct PulseSchedule: Equatable, Sendable {
    /// Start times of the pulses still lit, oldest first.
    private(set) var launches: [Double] = []
    private var last: Double?

    /// How long a pulse stays visible after it sets off, on the longest route.
    static let lifetime = 2.0 + 6 * PanelRhythm.afterglow

    mutating func advance(to time: Double, interval: Double?) {
        // A clock set back starts afresh.
        if let last, time < last { launches = []; self.last = nil }
        launches.removeAll { time - $0 > Self.lifetime }
        guard let interval else { return }
        if last.map({ time - $0 >= interval }) ?? true {
            launches.append(time)
            last = time
        }
    }
}
