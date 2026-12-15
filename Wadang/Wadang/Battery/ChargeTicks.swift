import Foundation

/// How the ticks of a charge scale look: the same reading of a status for the panel's 51 ticks and
/// the menu bar's 13 steps.
nonisolated enum ChargeTicks {
    enum Look: Equatable, Sendable { case lit, changing, unlit }

    /// Ticks evenly from 0% to 100%. One is lit up to the charge or, when it is falling, up to what
    /// will be left in half an hour; the ticks between the two are changing. While energy moves at
    /// least one tick shows it: the next to light while charging, the last one lit while draining.
    /// `rounded` goes to the nearest tick instead of the last one reached, for a scale so short that
    /// a low charge would light nothing.
    static func looks(_ status: BatteryStatus, count: Int, rounded: Bool = false) -> [Look] {
        func onTick(_ level: Double) -> Double { rounded ? (level * Double(count - 1)).rounded() / Double(count - 1) : level }
        let now = onTick(status.level), then = onTick(status.level + status.forecast)
        let low = min(now, then) + 1e-9, high = max(now, then) + 1e-9
        var looks = (0..<count).map { i -> Look in
            let value = Double(i) / Double(count - 1)
            return value <= low ? .lit : value <= high ? .changing : .unlit
        }
        if !looks.contains(.changing) {
            switch status.direction {
            case .up: if let next = looks.firstIndex(of: .unlit) { looks[next] = .changing }
            case .down: if let last = looks.lastIndex(of: .lit) { looks[last] = .changing }
            case .none: break
            }
        }
        return looks
    }
}

nonisolated extension BatteryStatus {
    enum Direction: Equatable, Sendable { case up, down }

    /// Which way the charge is going; nil while less than a watt moves.
    var direction: Direction? {
        switch flow {
        case .charging: .up
        case .pluggedDraining: .down
        case .pluggedIdle: nil
        case .onBattery: (batteryWatts ?? 0) <= -Self.idleThresholdWatts ? .down : nil
        }
    }

    var isLow: Bool { label == .lowBattery }
    /// The charger cannot keep up.
    var isUndersupplied: Bool { flow == .pluggedDraining }
}
