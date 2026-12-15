import AppKit
import SwiftUI

/// The face every small circle has, whatever its module: one ring of ticks that lights from the
/// bottom up both halves at once, to the same height, so it reads the same on either side of the big
/// circle. A lit tick tapers and fades in towards the figure in the middle, so the ring and its
/// figure are one drawing; the name, or a sign in its place, sits in the ring's opening at the bottom.
nonisolated struct SideDial: Sendable {
    enum Reading: Equatable, Sendable {
        /// With a small unit after it.
        case figure(String, unit: String)
        case time(String)
        /// Nothing to show.
        case none
        /// The broken connection, where the figure would be.
        case offline
    }

    enum Foot: Equatable, Sendable {
        case name(String)
        case plug(accent: Bool)
        case battery
        /// How the Mac is connected; nil while not known.
        case link(NetStatus.Link?)
        case none
    }

    /// From the bottom tick to the top one, along either half.
    static let steps = 25

    /// 0 to 1; nil lights nothing, while 0 still lights the bottom ticks.
    let level: Double?
    let color: NSColor
    let reading: Reading
    let foot: Foot

    struct Spot: Equatable, Sendable {
        let step: Int
        let degrees: Double
    }

    /// The ring's ticks, `opening` degrees clear on either side of the bottom, without those the
    /// circle in front would cover or cut.
    static func spots(_ seat: Seat, opening: Double) -> [Spot] {
        let clear = (seat.front.map { $0.radius + $0.seam } ?? 0) + 6.5 * seat.radius / 66
        return [1.0, -1.0].flatMap { half in
            (0...steps).compactMap { step in
                // The top tick belongs to both halves.
                if half < 0, step == steps { return nil }
                let degrees = 180 + half * (opening + (180 - opening) * Double(step) / Double(steps)), p = Print.point(degrees, 0.92 * seat.radius)
                return seat.front != nil && hypot(p.x - seat.frontOffset, p.y) < clear ? nil : Spot(step: step, degrees: degrees)
            }
        }
    }

    func isLit(_ step: Int) -> Bool {
        guard let level else { return false }
        return Double(step) / Double(Self.steps) <= level + 1e-9
    }

    func draw(_ ctx: GraphicsContext, seat: Seat, palette: Palette) {
        let r = seat.radius, s = r / 66, isFar = seat.depth == 0
        let name = footName(seat, palette)
        let opening = max(20, name.map { $0.span / 2 + Double(3 * s / (Print.RingLabel.radius * r)) * 180 / .pi } ?? 0)
        let spots = Self.spots(seat, opening: opening)
        Print.ticks(ctx, spots.filter { !isLit($0.step) }.map { Print.Tick(degrees: $0.degrees, from: 0.92, width: 0.7 * s, color: palette.gray) }, radius: r)
        drawRays(ctx, spots.filter { isLit($0.step) }.map(\.degrees), radius: r, scale: s)
        name?.draw(ctx)

        let foot = CGPoint(x: 0, y: Print.RingLabel.radius * r)
        switch self.foot {
        case .name, .none: break
        case .plug(let accent): drawPlug(ctx, at: foot, scale: s, accent ? palette.accent : palette.ink)
        case .battery: drawBattery(ctx, at: foot, scale: s, palette.ink)
        case .link(let link): LinkSign(link: link).draw(ctx, at: CGPoint(x: 0, y: foot.y - 0.3), scale: isFar ? 0.58 : 0.74, palette: palette)
        }

        // The figure's middle is the ring's.
        func center(_ reading: Print.Reading, size: CGFloat) { reading.draw(ctx, centerX: 0, baseline: 0.352 * size) }
        let size: CGFloat = isFar ? 18 : 24
        switch reading {
        case .figure(let figure, let unit):
            center(.init(number: Print.figure(figure, size: size, color: color), unit: Print.Run(unit, .systemFont(ofSize: isFar ? 7.5 : 9), color: palette.gray),
                         gap: 1.4 * s), size: size)
        case .time(let time):
            let size: CGFloat = isFar ? 15 : 20
            center(.init(number: Print.figure(time, size: size, color: color), unit: nil, gap: 0), size: size)
        case .none: center(.init(number: Print.figure("–", size: size, color: palette.gray), unit: nil, gap: 0), size: size)
        case .offline: LinkSign.drawOffline(ctx, at: CGPoint(x: 0, y: s), scale: isFar ? 1.7 : 2.2, width: isFar ? 1.5 : 1.9, palette: palette)
        }
    }

    /// The name in capitals, as wide as the ring can open before the circle in front hides it.
    private func footName(_ seat: Seat, _ palette: Palette) -> Print.RingLabel? {
        guard case .name(let name) = foot else { return nil }
        let isFar = seat.depth == 0, chinese = name.unicodeScalars.contains { $0.value >= 0x2E80 }
        let size: CGFloat = chinese ? (isFar ? 6.2 : 7.5) : (isFar ? 5.8 : 7)
        return Print.RingLabel(name.uppercased(), size: size, color: palette.gray, faceRadius: seat.radius, within: 1.25 * seat.radius)
    }

    /// The lit ticks: as any tick on the ring, then on towards the middle, narrowing and fading.
    private func drawRays(_ ctx: GraphicsContext, _ angles: [Double], radius r: CGFloat, scale: CGFloat) {
        let outer = 0.955 * r, ring = 0.855 * r, tip = 0.4 * r, half = 0.75 * scale
        var rays = Path()
        for degrees in angles {
            let turn = CGAffineTransform(rotationAngle: degrees * .pi / 180)
            rays.addLines([CGPoint(x: -half, y: -outer), CGPoint(x: half, y: -outer), CGPoint(x: half, y: -ring), CGPoint(x: 0, y: -tip),
                           CGPoint(x: -half, y: -ring)].map { $0.applying(turn) })
            rays.closeSubpath()
        }
        let color = Color(nsColor: color)
        let fade = Gradient(stops: [.init(color: color.opacity(0), location: tip / outer), .init(color: color.opacity(0.12), location: 0.64),
                                    .init(color: color.opacity(0.4), location: 0.8), .init(color: color, location: ring / outer),
                                    .init(color: color, location: 1)])
        ctx.fill(rays, with: .radialGradient(fade, center: .zero, startRadius: 0, endRadius: outer))
    }

    /// A plug lying on its side with its bit of wire, 14.8pt long.
    private func drawPlug(_ ctx: GraphicsContext, at c: CGPoint, scale: CGFloat, _ color: NSColor) {
        var plug = Path(roundedRect: CGRect(x: -1.6, y: -3.3, width: 5.6, height: 6.6), cornerRadius: 1.6)
        plug.addRect(CGRect(x: -7.4, y: -0.65, width: 5.8, height: 1.3))
        for y in [-1.7, 1.7] { plug.addRect(CGRect(x: 4, y: y - 0.6, width: 3.4, height: 1.2)) }
        fill(ctx, plug, at: c, scale: scale, color)
    }

    /// A battery lying on its side, 10.2pt long.
    private func drawBattery(_ ctx: GraphicsContext, at c: CGPoint, scale: CGFloat, _ color: NSColor) {
        var battery = Path(roundedRect: CGRect(x: -4.9, y: -2.4, width: 8.6, height: 4.8), cornerRadius: 1.4)
        battery.addRoundedRect(in: CGRect(x: 4.2, y: -1.1, width: 1.1, height: 2.2), cornerSize: CGSize(width: 0.5, height: 0.5))
        fill(ctx, battery, at: c, scale: scale, color)
    }

    private func fill(_ ctx: GraphicsContext, _ path: Path, at c: CGPoint, scale: CGFloat, _ color: NSColor) {
        ctx.fill(path.applying(CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: scale, y: scale)), with: .color(Color(nsColor: color)))
    }
}
