import CoreGraphics

/// Where a module's circle sits in the panel: the big one in front, or a small one behind it.
nonisolated enum Seat: Hashable, Sendable {
    case left, center, right

    /// The face's radius; the rim is outside it.
    var radius: CGFloat { self == .center ? 86 : 66 }
    var rim: CGFloat { self == .center ? 3 : 2.6 }
}

/// How the modules shown share the panel. Three: the one in focus in the middle, the one before it
/// (quota, clock, battery, round and round) on its left and the next on its right, so opening on
/// the clock matches the menu bar item. Two keep their sides and only trade sizes. One is alone.
nonisolated struct Arrangement: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        let module: Module
        let seat: Seat
        let x: CGFloat
    }

    static let height: CGFloat = 200
    /// The ring of card colour that sets the big circle off from the small ones.
    static let seam: CGFloat = 5.5
    /// How far a small circle's centre is from the big one's.
    static let apart: CGFloat = 132

    let modules: [Module]
    let focus: Module

    /// `focus` falls back to where the panel opens: the middle of three, the right one of two.
    init(modules: [Module], focus: Module? = nil) {
        self.modules = modules
        self.focus = focus.flatMap { modules.contains($0) ? $0 : nil } ?? modules[modules.count / 2]
    }

    var width: CGFloat {
        switch modules.count {
        case 1: 220
        case 2: 330
        default: 440
        }
    }

    /// One per module, in `modules` order.
    var places: [Place] {
        let at = modules.firstIndex(of: focus)!
        return modules.enumerated().map { i, module in
            switch (modules.count, i == at) {
            case (1, _): Place(module: module, seat: .center, x: 110)
            case (2, true): Place(module: module, seat: .center, x: i == 0 ? 110 : 88 + Self.apart)
            case (2, false): Place(module: module, seat: i == 0 ? .left : .right, x: i == 0 ? 88 : 110 + Self.apart)
            case (_, true): Place(module: module, seat: .center, x: 220)
            default:
                (i + 1) % modules.count == at
                    ? Place(module: module, seat: .left, x: 220 - Self.apart) : Place(module: module, seat: .right, x: 220 + Self.apart)
            }
        }
    }

    var center: Place { places.first { $0.seat == .center }! }
}
