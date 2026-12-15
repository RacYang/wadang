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
    /// The big circle's scale runs 260° round from `start`, its gap at the bottom.
    static let start = -130.0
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

    /// The hand: a straight accent bar with a short tail, under a cap.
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

    /// A figure with its small unit after it.
    struct Reading {
        let number: Run
        let unit: Run?
        let gap: CGFloat
        var width: CGFloat { number.width + (unit.map { gap + $0.width } ?? 0) }

        /// Draws it with its left end at `x` on `baseline`.
        func draw(_ ctx: GraphicsContext, x: CGFloat, baseline: CGFloat) {
            number.draw(ctx, x: x, baseline: baseline)
            unit?.draw(ctx, x: x + number.width + gap, baseline: baseline)
        }

        func draw(_ ctx: GraphicsContext, centerX: CGFloat, baseline: CGFloat) {
            draw(ctx, x: centerX - width / 2, baseline: baseline)
        }
    }

    /// The big circle's main figure, 28.
    static func reading(_ number: String, _ unit: String?, color: NSColor, gray: NSColor) -> Reading {
        Reading(number: figure(number, size: 28, color: color), unit: unit.map { Run($0, .systemFont(ofSize: 10.5), color: gray) }, gap: 2.3)
    }

    /// A second figure beside it, 10.5.
    static func smallReading(_ number: String, _ unit: String, color: NSColor, gray: NSColor) -> Reading {
        Reading(number: Run(number, .systemFont(ofSize: 10.5, weight: .medium), kern: -0.105, color: color),
                unit: Run(unit, .systemFont(ofSize: 7), color: gray), gap: 1.4)
    }

    /// A line of small text set along the ring of the scale, in its opening at the bottom: level with
    /// the ticks, upright, reading left to right.
    struct RingLabel {
        static let radius: CGFloat = 0.905
        private let letters: [Run]
        private let kern: CGFloat
        private let baseline: CGFloat
        private let faceRadius: CGFloat
        let width: CGFloat
        /// Clockwise from the bottom to the line's middle.
        let shift: Double

        /// Latin in medium, set open; Chinese in regular.
        init(_ s: String, size: CGFloat, color: NSColor, faceRadius: CGFloat, shift: Double = 0) {
            let chinese = s.unicodeScalars.contains { $0.value >= 0x2E80 }
            let font = NSFont.systemFont(ofSize: size, weight: chinese ? .regular : .medium)
            letters = s.map { Run(String($0), font, color: color) }
            kern = (chinese ? 0.03 : 0.1) * size
            // The letters' middle is on the ring, not their feet.
            baseline = Self.radius * faceRadius + (chinese ? 0.38 : 0.3525) * size
            width = letters.reduce(0) { $0 + $1.width } + kern * CGFloat(max(0, letters.count - 1))
            (self.faceRadius, self.shift) = (faceRadius, shift)
        }

        /// The same, cut short with an ellipsis where it would pass `width`.
        init(_ s: String, size: CGFloat, color: NSColor, faceRadius: CGFloat, within width: CGFloat) {
            var label = RingLabel(s, size: size, color: color, faceRadius: faceRadius), kept = s
            while label.width > width, kept.count > 1 {
                kept.removeLast()
                label = RingLabel(kept.trimmingCharacters(in: .whitespaces) + "…", size: size, color: color, faceRadius: faceRadius)
            }
            self = label
        }

        func shifted(_ degrees: Double) -> RingLabel { RingLabel(self, shift: degrees) }
        private init(_ other: RingLabel, shift: Double) {
            (letters, kern, baseline, faceRadius, width) = (other.letters, other.kern, other.baseline, other.faceRadius, other.width)
            self.shift = shift
        }

        /// How much of the ring it takes, in degrees.
        var span: Double { Double(width / baseline) * 180 / .pi }
        /// Its ends, with `margin` degrees more, as angles on the circle.
        func left(_ margin: Double = 0) -> Double { 180 + shift + span / 2 + margin }
        func right(_ margin: Double = 0) -> Double { 180 + shift - span / 2 - margin }

        func draw(_ ctx: GraphicsContext) {
            var x: CGFloat = 0
            for letter in letters {
                var c = ctx
                c.rotate(by: .degrees(shift + span / 2 - Double((x + letter.width / 2) / baseline) * 180 / .pi))
                letter.draw(c, centerX: 0, baseline: baseline)
                x += letter.width + kern
            }
        }

        /// The box round it and `margin` degrees more at either end.
        func frame(left: Double = 0, right: Double = 0) -> CGRect {
            let a = Print.point(self.left(left), RingLabel.radius * faceRadius), b = Print.point(self.right(right), RingLabel.radius * faceRadius)
            let top = min(a.y, b.y) - 6
            return CGRect(x: a.x, y: top, width: b.x - a.x, height: baseline + 2 - top)
        }
    }

    /// A chevron on the ring beside a label: smaller than the one beside plain text.
    static func ringChevron(_ ctx: GraphicsContext, _ kind: Chevron, at degrees: Double, radius: CGFloat, color: NSColor) {
        chevron(ctx, kind, at: point(degrees, RingLabel.radius * radius), size: 2.3, width: 1, color: color)
    }

    /// Where a second figure goes on a dial with a hand: by the tick at `degrees`, no lower than 78°
    /// to a side (below that is the main figure), and where the hand at `hand` would cross a box
    /// `size` there, moved along the ring as little as that takes.
    static func spotClearOfHand(_ degrees: Double, hand: Double, size: CGSize) -> CGPoint {
        let r = Seat.center.radius, lowest = 78.0
        let start = min(max(degrees, -lowest), lowest)
        func center(_ d: Double) -> CGPoint { point(d, 0.6 * r) }
        func isHit(_ d: Double) -> Bool {
            let box = CGRect(x: center(d).x - size.width / 2, y: center(d).y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -4, dy: -4)
            return stride(from: -0.2, through: 0.84, by: 0.02).contains { box.contains(point(hand, $0 * r)) }
        }
        let first = degrees <= hand ? -1.0 : 1.0
        for step in stride(from: 0.0, through: 2 * lowest, by: 2) {
            for side in [first, -first] {
                let d = start + side * step
                if abs(d) <= lowest, !isHit(d) { return center(d) }
            }
        }
        return center(start)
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
