import AppKit
import SwiftUI

/// The panel's colours, light and dark. The accent has one meaning: look here first.
nonisolated struct Palette: Sendable {
    let card: NSColor
    let face: NSColor
    let ink: NSColor
    let gray: NSColor
    let accent: NSColor
    /// The panel's hairline edge.
    let edge: NSColor
    /// How dark the shadows under the rims and hands are.
    let shadow: Double
    let isDark: Bool

    static let light = Palette(card: rgb(0xE9E7E1), face: rgb(0xFAF9F6), ink: rgb(0x1B1B1A), gray: rgb(0x6F6D67),
                               accent: rgb(0xF0641E), edge: .black.withAlphaComponent(0.08), shadow: 0.2, isDark: false)
    static let dark = Palette(card: rgb(0x1E1E20), face: rgb(0x0C0C0D), ink: rgb(0xF1EFE9), gray: rgb(0x9B9992),
                              accent: rgb(0xFF7A33), edge: .white.withAlphaComponent(0.08), shadow: 0.45, isDark: true)

    init(card: NSColor, face: NSColor, ink: NSColor, gray: NSColor, accent: NSColor, edge: NSColor, shadow: Double, isDark: Bool) {
        (self.card, self.face, self.ink, self.gray) = (card, face, ink, gray)
        (self.accent, self.edge, self.shadow, self.isDark) = (accent, edge, shadow, isDark)
    }

    static func of(_ scheme: ColorScheme) -> Palette { scheme == .dark ? .dark : .light }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// How every circle in the panel is printed. A `GraphicsContext` here has its origin at the
/// circle's centre, y down, in points; angles are degrees clockwise from the top, and radii of
/// marks on the face are shares of the face's radius.
nonisolated enum Print {
    /// The scale runs 260° round from its seat's start.
    static let sweep = 260.0

    static func point(_ degrees: Double, _ radius: CGFloat) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: radius * CGFloat(sin(a)), y: -radius * CGFloat(cos(a)))
    }

    // MARK: marks

    /// A flat-ended line across the scale.
    struct Tick {
        var degrees: Double
        var from: CGFloat
        var to: CGFloat = 0.955
        var width: CGFloat
        var color: NSColor
    }

    static func ticks(_ ctx: GraphicsContext, _ ticks: [Tick], radius: CGFloat) {
        for tick in ticks {
            var line = Path()
            line.move(to: point(tick.degrees, tick.from * radius))
            line.addLine(to: point(tick.degrees, tick.to * radius))
            ctx.stroke(line, with: .color(Color(nsColor: tick.color)), lineWidth: tick.width)
        }
    }

    /// An arc clockwise from `from` to `to`, `radius` in points, flat-ended.
    static func arc(_ ctx: GraphicsContext, from: Double, to: Double, radius: CGFloat, width: CGFloat, color: NSColor) {
        guard to > from else { return }
        var arc = Path()
        arc.addArc(center: .zero, radius: radius, startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false)
        ctx.stroke(arc, with: .color(Color(nsColor: color)), lineWidth: width)
    }

    /// The small gray triangle inside the scale, pointing out at `degrees`: where time says it would be.
    static func marker(_ ctx: GraphicsContext, _ degrees: Double, radius: CGFloat, color: NSColor) {
        var c = ctx
        c.rotate(by: .degrees(degrees))
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -0.845 * radius))
        p.addLine(to: CGPoint(x: -2.5, y: -0.79 * radius))
        p.addLine(to: CGPoint(x: 2.5, y: -0.79 * radius))
        p.closeSubpath()
        c.fill(p, with: .color(Color(nsColor: color)))
    }

    /// The big circle's hand: a straight accent bar with a short tail, under a cap.
    static func hand(_ ctx: GraphicsContext, _ degrees: Double, radius: CGFloat, palette: Palette) {
        shadowed(ctx, palette) { c in
            var bar = c
            bar.rotate(by: .degrees(degrees))
            bar.fill(Path(CGRect(x: -1.3, y: -0.84 * radius, width: 2.6, height: 1.04 * radius)), with: .color(Color(nsColor: palette.accent)))
            let cap = 0.07 * radius, dot = cap * 0.42
            c.fill(Path(ellipseIn: CGRect(x: -cap, y: -cap, width: 2 * cap, height: 2 * cap)), with: .color(Color(nsColor: palette.ink)))
            c.fill(Path(ellipseIn: CGRect(x: -dot, y: -dot, width: 2 * dot, height: 2 * dot)), with: .color(Color(nsColor: palette.accent)))
        }
    }

    /// A small circle's hand: only its tip. Where it lies over the clock's band it is cut out of
    /// the band in the face's colour.
    static func tip(_ ctx: GraphicsContext, _ degrees: Double, radius: CGFloat, overBand: Bool = false, palette: Palette) {
        func piece(_ c: GraphicsContext, _ from: CGFloat, _ to: CGFloat, _ color: NSColor) {
            var c = c
            c.rotate(by: .degrees(degrees))
            c.fill(Path(CGRect(x: -1.1, y: -to * radius, width: 2.2, height: (to - from) * radius)), with: .color(Color(nsColor: color)))
        }
        shadowed(ctx, palette) { piece($0, 0.6, overBand ? 0.85 : 0.97, palette.ink) }
        if overBand { piece(ctx, 0.85, 0.965, palette.face) }
    }

    private static func shadowed(_ ctx: GraphicsContext, _ palette: Palette, _ body: (inout GraphicsContext) -> Void) {
        var ctx = ctx
        ctx.addFilter(.shadow(color: .black.opacity(palette.shadow), radius: 0.8, x: 0.8, y: 1.6))
        // One layer, so the pieces cast one shadow and none on each other.
        ctx.drawLayer { body(&$0) }
    }

    enum Chevron { case down, forward, back }

    /// A thin chevron centred at `at`, `size` from its point to its open side.
    static func chevron(_ ctx: GraphicsContext, _ kind: Chevron, at c: CGPoint, size s: CGFloat, width: CGFloat, color: NSColor) {
        var p = Path()
        switch kind {
        case .down:
            p.move(to: CGPoint(x: c.x - s, y: c.y - s / 2))
            p.addLine(to: CGPoint(x: c.x, y: c.y + s / 2))
            p.addLine(to: CGPoint(x: c.x + s, y: c.y - s / 2))
        case .forward, .back:
            let d: CGFloat = kind == .forward ? 1 : -1
            p.move(to: CGPoint(x: c.x - d * s / 2, y: c.y - s))
            p.addLine(to: CGPoint(x: c.x + d * s / 2, y: c.y))
            p.addLine(to: CGPoint(x: c.x - d * s / 2, y: c.y + s))
        }
        ctx.stroke(p, with: .color(Color(nsColor: color)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    // MARK: text

    /// One line of text in one font, measured once.
    struct Run {
        let line: CTLine
        let width: CGFloat

        init(_ s: String, _ font: NSFont, kern: CGFloat = 0, color: NSColor) {
            line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
                .font: font, .kern: kern,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
            ]))
            width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - kern
        }

        /// Draws it with its left end at `x` on `baseline`.
        func draw(_ ctx: GraphicsContext, x: CGFloat, baseline: CGFloat) {
            ctx.withCGContext { cg in
                // Smoothing would thicken the light figures.
                cg.setShouldSmoothFonts(false)
                cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                cg.textPosition = CGPoint(x: x, y: baseline)
                CTLineDraw(line, cg)
            }
        }

        func draw(_ ctx: GraphicsContext, centerX: CGFloat, baseline: CGFloat) {
            draw(ctx, x: centerX - width / 2, baseline: baseline)
        }
    }

    /// A light figure.
    static func figure(_ s: String, size: CGFloat, color: NSColor) -> Run {
        Run(s, .systemFont(ofSize: size, weight: .light), kern: -0.02 * size, color: color)
    }

    /// A name or a line of small text: Latin in medium, Chinese in regular and, on its own, a
    /// little open.
    static func label(_ s: String, size: CGFloat, color: NSColor) -> Run {
        func chinese(_ c: Unicode.Scalar) -> Bool { c.value >= 0x2E80 }
        let all = s.unicodeScalars
        return Run(s, .systemFont(ofSize: size, weight: all.contains(where: chinese) ? .regular : .medium),
                   kern: all.allSatisfy(chinese) ? 0.03 * size : 0, color: color)
    }

    /// `label`, cut short with an ellipsis where it would pass `width`.
    static func label(_ s: String, size: CGFloat, color: NSColor, within width: CGFloat) -> Run {
        var run = label(s, size: size, color: color), kept = s
        while run.width > width, kept.count > 1 {
            kept.removeLast()
            run = label(kept.trimmingCharacters(in: .whitespaces) + "…", size: size, color: color)
        }
        return run
    }

    /// A figure and its percent sign, the pair centred on `centerX`.
    static func percent(_ ctx: GraphicsContext, _ s: String, size: CGFloat, centerX: CGFloat, baseline: CGFloat, color: NSColor, gray: NSColor) {
        let number = figure(s, size: size, color: color)
        let sign = Run("%", .systemFont(ofSize: size >= 28 ? 10.5 : 8.5), color: gray)
        let gap: CGFloat = 2.3, left = centerX - (number.width + gap + sign.width) / 2
        number.draw(ctx, x: left, baseline: baseline)
        sign.draw(ctx, x: left + number.width + gap, baseline: baseline)
    }

    // MARK: labels by the scale

    /// Where a label `width` wide goes for a run of ticks whose middle is at `degrees`: `radius` out
    /// along it, drawn in a little from the sides, and never over the scale or its triangles.
    static func labelSpot(_ degrees: Double, radius: CGFloat, width: CGFloat) -> CGPoint {
        var p = point(degrees, radius)
        if p.x < -20 { p.x += 2 } else if p.x > 20 { p.x -= 4 }
        let reach = max(0, sqrt(max(0, 66 * 66 - p.y * p.y)) - width / 2)
        p.x = min(max(p.x, -reach), reach)
        return p
    }

    /// One label per run, each by the middle of its own; where runs are too short for the labels to
    /// stand apart they are pushed on round the scale, and back again where that would pass its end.
    static func labelSpots(_ middles: [Double], radius: CGFloat, widths: [CGFloat]) -> [CGPoint] {
        func spot(_ degrees: Double, _ i: Int) -> CGPoint { labelSpot(degrees, radius: radius, width: widths[i]) }
        func overlap(_ a: CGPoint, _ i: Int, _ b: CGPoint, _ j: Int) -> Bool {
            abs(a.x - b.x) < (widths[i] + widths[j]) / 2 + 4 && abs(a.y - b.y) < 27
        }
        let first = -118.0, last = 118.0
        var at = middles.map { min(max($0, first), last) }
        for i in at.indices.dropFirst() {
            at[i] = max(at[i], at[i - 1])
            while at[i] < 180, overlap(spot(at[i], i), i, spot(at[i - 1], i - 1), i - 1) { at[i] += 1 }
        }
        if let end = at.last, end > last {
            at[at.count - 1] = last
            for i in at.indices.dropLast().reversed() {
                while at[i] > -180, overlap(spot(at[i], i), i, spot(at[i + 1], i + 1), i + 1) { at[i] -= 1 }
            }
        }
        return at.indices.map { spot(at[$0], $0) }
    }
}
