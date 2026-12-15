import AppKit
import SwiftUI

/// The face every small circle has, whatever its module: one ring of ticks that lights from the
/// bottom up both halves at once, to the same height, so it reads the same on either side of the big
/// circle. A module adds only its figure and what goes under it, at the same heights on both sides:
/// a figure with nothing under it stays level with the one across.
nonisolated struct SideDial: Sendable {
    /// From the bottom tick to the top one, along either half.
    static let steps = 25

    static let percentSize: CGFloat = 22
    static let timeSize: CGFloat = 20
    static let figureBaseline: CGFloat = 1.2
    static let nameBaseline: CGFloat = 17

    let seat: Seat
    /// 0 to 1; nil lights nothing, while 0 still lights the bottom tick.
    let level: Double?
    let color: NSColor

    struct Spot: Equatable, Sendable {
        let step: Int
        let degrees: Double
    }

    /// The ring's ticks, without those the big circle would cover or cut.
    static func spots(_ seat: Seat) -> [Spot] {
        let away = seat == .left ? Arrangement.apart : -Arrangement.apart
        let clear = Seat.center.radius + Arrangement.seam + 6.5
        return [1.0, -1.0].flatMap { half in
            (0...steps).compactMap { step in
                // The bottom and the top tick belong to both halves.
                if half < 0, step == 0 || step == steps { return nil }
                let degrees = 180 + half * 180 * Double(step) / Double(steps), p = Print.point(degrees, 0.92 * seat.radius)
                return hypot(p.x - away, p.y) < clear ? nil : Spot(step: step, degrees: degrees)
            }
        }
    }

    func isLit(_ step: Int) -> Bool {
        guard let level else { return false }
        return Double(step) / Double(Self.steps) <= level + 1e-9
    }

    func draw(_ ctx: GraphicsContext, palette: Palette) {
        Print.ticks(ctx, Self.spots(seat).map { spot in
            isLit(spot.step)
                ? Print.Tick(degrees: spot.degrees, from: 0.855, width: 1.5, color: color)
                : Print.Tick(degrees: spot.degrees, from: 0.92, width: 0.7, color: palette.gray)
        }, radius: seat.radius)
    }
}
