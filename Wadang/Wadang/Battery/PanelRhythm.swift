import Foundation

/// How the battery gauge moves, worked out from the power figures. The only motion is the current:
/// one pulse that comes up the supply's wire, sweeps the whole scale and leaves by the use's wire,
/// repeating faster the more power moves. On battery the battery itself is the source, so the pulse starts
/// on the scale. Nothing moves for decoration and nothing breathes at rest.
/// Timing only; drawing is in BatteryGauge.swift.
nonisolated struct PanelRhythm: Equatable, Sendable {
    /// Seconds from one pulse to the next; nil when no power moves.
    var interval: Double?
    /// Whether the pulse starts at the adapter and comes up the supply's wire. On battery, or when the
    /// adapter gives nothing, it starts on the scale, the battery itself.
    var fromAdapter: Bool

    init(status: BatteryStatus) {
        let supply = status.connected ? status.adapterWatts.flatMap { $0 >= 1 ? $0 : nil } : nil
        fromAdapter = supply != nil
        interval = (supply ?? status.loadWatts.flatMap { $0 >= 1 ? $0 : nil }).map(Self.interval)
    }

    /// Seconds a pulse takes from one end of its route to the other.
    static let travel = 1.6
    /// Seconds a lit spot takes to fade to a third once the pulse has passed it, so the whole scale
    /// is still glowing as the pulse leaves it.
    static let afterglow = 0.45

    /// One pulse every 3.9 seconds at 14W, 2.3 at 30W, 1.8 at 60W and up; 6 at the slowest.
    static func interval(_ watts: Double) -> Double {
        min(6, max(1.8, 1 + 40 / watts))
    }

    /// Seconds into its run at which the pulse reaches `fraction` of its route. It eases in and
    /// out, so it gathers up the wire, rushes round the scale and slows down on the way out: the
    /// inverse of smoothstep.
    static func arrival(_ fraction: Double) -> Double {
        let x = min(1, max(0, fraction))
        return travel * (0.5 - sin(asin(1 - 2 * x) / 3))
    }

    /// How brightly the spot at `fraction` of the route glows `age` seconds after its pulse set
    /// off, 0 to 1: full as the pulse reaches it, fading after, with a short soft edge ahead.
    static func glow(at fraction: Double, age: Double) -> Double {
        let since = age - arrival(fraction)
        return since >= 0 ? exp(-since / afterglow) : exp(-pow(since / 0.05, 2))
    }
}

/// When the pulses set off. Each pulse runs its whole route once it has left; the watts
/// only decide when the next one leaves, counted from the last, so a change in power never moves
/// or restarts a pulse on its way. The first leaves as soon as the panel shows the gauge.
nonisolated struct PulseSchedule: Equatable, Sendable {
    /// Start times of the pulses still lit, oldest first.
    private(set) var launches: [Double] = []
    private var last: Double?

    /// How long a pulse stays visible after it sets off.
    static let lifetime = PanelRhythm.travel + 6 * PanelRhythm.afterglow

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
