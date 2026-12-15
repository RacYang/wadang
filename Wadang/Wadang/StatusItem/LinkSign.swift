import AppKit
import SwiftUI

/// How the Mac is connected, as a sign: Wi-Fi's arcs lit for the signal, or a line joining two ends
/// for a cable; through a VPN or a proxy, under an arch. Gray while not known.
nonisolated struct LinkSign: Sendable {
    let link: NetStatus.Link?

    /// At `scale` 1 the widest arc is 10pt across.
    func draw(_ ctx: GraphicsContext, at c: CGPoint, scale k: CGFloat, palette: Palette) {
        let width = 1.15 * k
        switch link?.kind {
        case .wired: Self.cable(ctx, at: c, scale: k, width: width, palette.ink)
        case .wifi(let bars): Self.arcs(ctx, at: c, scale: k, width: width, dot: palette.ink) { $0 < bars ? palette.ink : palette.gray.withAlphaComponent(0.55) }
        case nil:
            let faint = palette.gray.withAlphaComponent(0.55)
            Self.arcs(ctx, at: c, scale: k, width: width, dot: faint) { _ in faint }
        }
        if link?.isTunneled == true {
            let half = 8.6 * k, foot = c.y + 4.2 * k, spring = c.y + 0.6 * k
            var arch = Path()
            arch.move(to: CGPoint(x: c.x - half, y: foot))
            arch.addLine(to: CGPoint(x: c.x - half, y: spring))
            arch.addArc(center: CGPoint(x: c.x, y: spring), radius: half, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            arch.addLine(to: CGPoint(x: c.x + half, y: foot))
            ctx.stroke(arch, with: .color(Color(nsColor: palette.gray)), style: StrokeStyle(lineWidth: 0.85 * width, lineCap: .round))
        }
    }

    /// No connection: the arcs struck through, in the accent.
    static func drawOffline(_ ctx: GraphicsContext, at c: CGPoint, scale k: CGFloat, width: CGFloat, palette: Palette) {
        let faint = palette.accent.withAlphaComponent(0.45), foot = c.y + 3.2 * k
        arcs(ctx, at: c, scale: k, width: width, dot: faint) { _ in faint }
        var slash = Path()
        slash.move(to: CGPoint(x: c.x - 5.2 * k, y: foot - 8 * k))
        slash.addLine(to: CGPoint(x: c.x + 5.2 * k, y: foot + 1.4 * k))
        ctx.stroke(slash, with: .color(Color(nsColor: palette.accent)), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private static func dot(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(nsColor: color)))
    }

    private static func arcs(_ ctx: GraphicsContext, at c: CGPoint, scale k: CGFloat, width: CGFloat, dot color: NSColor, _ arcColor: (Int) -> NSColor) {
        let foot = c.y + 3.2 * k
        dot(ctx, c.x, foot, max(k, 0.8 * width), color)
        for (i, r) in [2.9, 5.1, 7.3].enumerated() {
            var arc = Path()
            arc.addArc(center: CGPoint(x: c.x, y: foot), radius: r * k, startAngle: .degrees(-134), endAngle: .degrees(-46), clockwise: false)
            ctx.stroke(arc, with: .color(Color(nsColor: arcColor(i))), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    private static func cable(_ ctx: GraphicsContext, at c: CGPoint, scale k: CGFloat, width: CGFloat, _ color: NSColor) {
        let x = 4.9 * k, y = 2.5 * k, middle = c.y - 0.4 * k
        var line = Path()
        line.move(to: CGPoint(x: c.x - x, y: middle + y))
        line.addCurve(to: CGPoint(x: c.x + x, y: middle - y), control1: CGPoint(x: c.x + 3.2 * k, y: middle + y), control2: CGPoint(x: c.x - 3.2 * k, y: middle - y))
        ctx.stroke(line, with: .color(Color(nsColor: color)), lineWidth: width)
        dot(ctx, c.x - x, middle + y, 1.5 * k, color)
        dot(ctx, c.x + x, middle - y, 1.5 * k, color)
    }
}
