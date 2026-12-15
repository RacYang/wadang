import AppKit
import SwiftUI

/// The network as a speedometer on a scale of tenfolds, 10 KB/s to 1 GB/s: the hand points at the
/// speed down and the ticks are lit to the speed up, each with its figure and an arrow; at the bottom
/// how the Mac is connected. With no connection the hand is at rest and the broken sign, in the
/// accent, takes the figure's place. On a side: the speed down.
nonisolated struct NetGauge: Sendable {
    /// Nil while there is no reading.
    let status: NetStatus?

    /// The scale's marks, in bytes per second: 1 to 9 of each tenfold.
    private static let marks: [(speed: Double, digit: Int)] =
        (0..<5).flatMap { decade in (1...9).map { (Double($0) * pow(10, Double(decade + 4)), $0) } } + [(1e9, 1)]

    private static func degrees(_ share: Double) -> Double { Print.start + Print.sweep * share }

    func drawCenter(_ ctx: GraphicsContext, palette: Palette) {
        let r = Seat.center.radius
        guard case .online(let link, let down, let up) = status else {
            drawScale(ctx, up: nil, palette)
            if status?.isOffline == true {
                LinkSign.drawOffline(ctx, at: CGPoint(x: 0, y: 37), scale: 2.5, width: 2.1, palette: palette)
            } else {
                Print.reading("–", nil, color: palette.gray, gray: palette.gray).draw(ctx, centerX: 0, baseline: 44.3)
                drawLink(ctx, nil, palette)
            }
            Print.hand(ctx, Print.start, radius: r, palette: palette)
            return
        }
        drawScale(ctx, up: up, palette)
        let hand = Self.degrees(down.share)

        let main = Print.reading(down.figure, down.unit, color: palette.ink, gray: palette.gray)
        let lead: CGFloat = 12.4, left = -(lead + main.width) / 2
        drawArrow(ctx, at: CGPoint(x: left + 3.96, y: 34.4), down: true, height: 11, width: 1.26, palette.gray)
        main.draw(ctx, x: left + lead, baseline: 44.3)

        let small = Print.smallReading(up.figure, up.unit, color: palette.ink, gray: palette.gray), smallLead: CGFloat = 6.4
        let width = smallLead + small.width
        let at = Print.spotClearOfHand(Self.degrees(up.share), hand: hand, size: CGSize(width: width, height: 12))
        drawArrow(ctx, at: CGPoint(x: at.x - width / 2 + 2.34, y: at.y), down: false, height: 6.5, width: 0.9, palette.gray)
        small.draw(ctx, x: at.x - width / 2 + smallLead, baseline: at.y + 3.7)

        drawLink(ctx, link, palette)
        Print.hand(ctx, hand, radius: r, palette: palette)
    }

    private func drawScale(_ ctx: GraphicsContext, up: NetSpeed?, _ palette: Palette) {
        Print.ticks(ctx, Self.marks.map { speed, digit in
            let degrees = Self.degrees(NetSpeed.share(speed)), lit = up.map { speed <= $0.bytesPerSecond * 1.0001 || speed == Self.marks[0].speed } ?? false
            let (from, width): (CGFloat, CGFloat) = switch (digit, lit) {
            case (1, true): (0.855, 1.6)
            case (5, true): (0.878, 1.2)
            case (_, true): (0.9, 1)
            case (1, false): (0.895, 0.8)
            case (5, false): (0.91, 0.7)
            case (_, false): (0.925, 0.6)
            }
            return Print.Tick(degrees: degrees, from: from, width: width, color: lit ? palette.ink : palette.gray)
        }, radius: Seat.center.radius)
    }

    private func drawLink(_ ctx: GraphicsContext, _ link: NetStatus.Link?, _ palette: Palette) {
        LinkSign(link: link).draw(ctx, at: CGPoint(x: 0, y: Print.RingLabel.radius * Seat.center.radius + 0.4), scale: 1, palette: palette)
    }

    private func drawArrow(_ ctx: GraphicsContext, at c: CGPoint, down: Bool, height: CGFloat, width: CGFloat, _ color: NSColor) {
        let d: CGFloat = down ? 1 : -1, tip = c.y + d * height / 2, a = 0.36 * height
        var arrow = Path()
        arrow.move(to: CGPoint(x: c.x, y: c.y - d * height / 2))
        arrow.addLine(to: CGPoint(x: c.x, y: tip))
        arrow.move(to: CGPoint(x: c.x - a, y: tip - d * a))
        arrow.addLine(to: CGPoint(x: c.x, y: tip))
        arrow.addLine(to: CGPoint(x: c.x + a, y: tip - d * a))
        ctx.stroke(arrow, with: .color(Color(nsColor: color)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    // MARK: on a side

    func side(_ palette: Palette) -> SideDial {
        switch status {
        case nil: SideDial(level: nil, color: palette.gray, reading: .none, foot: .link(nil))
        case .offline: SideDial(level: nil, color: palette.accent, reading: .offline, foot: .none)
        case .online(let link, let down, _):
            SideDial(level: down.share, color: palette.ink, reading: .figure(down.figure, unit: down.unit), foot: .link(link))
        }
    }
}
