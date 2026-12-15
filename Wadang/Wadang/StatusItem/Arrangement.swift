import CoreGraphics

/// Where a module's circle sits in the panel: the big one in front, the small ones at its sides
/// partly behind it, and past those the smallest, partly behind them.
nonisolated enum Seat: Hashable, Sendable {
    case farLeft, left, center, right, farRight

    /// The face's radius; the rim is outside it.
    var radius: CGFloat {
        switch self {
        case .center: 86
        case .left, .right: 66
        case .farLeft, .farRight: 50
        }
    }
    var rim: CGFloat {
        switch self {
        case .center: 3
        case .left, .right: 2.6
        case .farLeft, .farRight: 2
        }
    }
    /// The ring of card colour that sets a circle off from those behind it.
    var seam: CGFloat { self == .center ? 5.5 : 5.1 }
    /// 2 in front, 0 at the back.
    var depth: Int { self == .center ? 2 : self == .left || self == .right ? 1 : 0 }
    var isLeft: Bool { self == .left || self == .farLeft }

    /// The circle that covers part of this one.
    var front: Seat? {
        switch self {
        case .center: nil
        case .left, .right: .center
        case .farLeft: .left
        case .farRight: .right
        }
    }
    /// How far this circle's centre is from that one's.
    var apart: CGFloat { depth == 1 ? 132 : 102 }
    /// Where the circle in front of this one is, seen from this one's centre.
    var frontOffset: CGFloat { isLeft ? apart : -apart }
}

/// How the modules shown share the panel. From three on, the one in focus is in the middle and the
/// others keep their order round and round (quota, network, clock, load, battery, quota…): with all
/// five, two on either side, so opening on the clock matches the menu bar item. Two keep their
/// sides and only trade sizes. One is alone.
nonisolated struct Arrangement: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        let module: Module
        let seat: Seat
        let x: CGFloat
    }

    static let height: CGFloat = 200
    private static let near: CGFloat = 132, far: CGFloat = 102

    let modules: [Module]
    let focus: Module

    /// `focus` falls back to where the panel opens: the middle one, of an even number the right of
    /// the two.
    init(modules: [Module], focus: Module? = nil) {
        self.modules = modules
        self.focus = focus.flatMap { modules.contains($0) ? $0 : nil } ?? modules[modules.count / 2]
    }

    var width: CGFloat {
        switch modules.count {
        case 1: 220
        case 2: 330
        case 3: 440
        case 4: 526
        default: 612
        }
    }

    /// One per module, in `modules` order.
    var places: [Place] {
        let at = modules.firstIndex(of: focus)!, count = modules.count
        return modules.enumerated().map { i, module in
            switch (count, i == at) {
            case (1, _): return Place(module: module, seat: .center, x: 110)
            case (2, true): return Place(module: module, seat: .center, x: i == 0 ? 110 : 88 + Self.near)
            case (2, false): return Place(module: module, seat: i == 0 ? .left : .right, x: i == 0 ? 88 : 110 + Self.near)
            default:
                // Steps from the middle, negative to the left; of four, two are on the left.
                let steps = (i - at + count / 2 + count) % count - count / 2
                let seat: Seat = [-2: .farLeft, -1: .left, 0: .center, 1: .right, 2: .farRight][steps]!
                let middle: CGFloat = count == 3 ? 88 + Self.near : 72 + Self.far + Self.near
                let out = [0, Self.near, Self.near + Self.far][abs(steps)]
                return Place(module: module, seat: seat, x: steps < 0 ? middle - out : middle + out)
            }
        }
    }

    var center: Place { places.first { $0.seat == .center }! }
}
