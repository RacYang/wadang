import AppKit
import SwiftUI

/// The one dial printing all three cards share, after classic watch dials: a railway track (two
/// hairlines holding fine ticks, the majors longer), lume hands from the centre, the figures set at
/// six o'clock where the hand never sweeps, and a small picture in the ring's opening.
///
/// Everything is drawn into a `Canvas` in card points (y down). Text goes through Core Text so the
/// figures can be centred on their ink rather than on their advance widths.
nonisolated enum DialPrint {
    static let center = CGPoint(x: 150, y: 140)
    /// 270°, open at the bottom: from lower left clockwise to lower right.
    static let start = Double.pi * 0.75
    static let end = Double.pi * 2.25
    static let outer: CGFloat = 112
    static let inner: CGFloat = 103
    static let middle = (outer + inner) / 2
    /// Where a reading hand's tip reaches.
    static let tip: CGFloat = 99
    /// Major ticks reach this much further in.
    static let majorReach: CGFloat = 6

    /// The figure at six o'clock: its caps' top, its size; the line under it; the opening's picture.
    static let figureTop: CGFloat = 164
    static let figureSize: CGFloat = 38
    static let lineBaseline: CGFloat = 212
    static let openingY: CGFloat = 244

    static let ink = NSColor.white
    static let amber = NSColor(srgbRed: 1, green: 159 / 255, blue: 10 / 255, alpha: 1)
    static let background = NSColor(srgbRed: 10 / 255, green: 10 / 255, blue: 12 / 255, alpha: 1)

    static func angle(_ fraction: Double) -> Double { start + (end - start) * fraction }

    static func point(_ angle: Double, _ radius: CGFloat, around c: CGPoint = center) -> CGPoint {
        CGPoint(x: c.x + radius * CGFloat(cos(angle)), y: c.y + radius * CGFloat(sin(angle)))
    }

    // MARK: the track

    /// One tick: flat ends, from `from` out to `to` along `angle`; `glow` is the strength of its
    /// light, 0 for an unlit tick.
    struct Mark {
        var angle: Double
        var from: CGFloat
        var to: CGFloat = DialPrint.outer
        var width: CGFloat
        var color: NSColor
        var glow: Double = 0
    }

    /// A tick of the standard track: a major is thicker and reaches further in.
    static func mark(_ angle: Double, major: Bool, color: NSColor, glow: Double = 0) -> Mark {
        Mark(angle: angle, from: major ? inner - majorReach : inner, width: major ? 1.8 : 1.1, color: color, glow: glow)
    }

    /// An unlit tick of the standard track.
    static func unlit(_ angle: Double, major: Bool) -> Mark {
        mark(angle, major: major, color: ink.withAlphaComponent(major ? 0.36 : 0.26))
    }

    /// The two hairlines holding the ticks, from `a0` to `a1`.
    static func hairlines(_ ctx: inout GraphicsContext, from a0: Double = start, to a1: Double = end, scale: Double = 1) {
        for r in [outer, inner] {
            var arc = Path()
            arc.addArc(center: center, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
            ctx.stroke(arc, with: .color(.white.opacity(0.2 * scale)), lineWidth: 0.6)
        }
    }

    /// Draws ticks; the lit ones carry a soft light of their own colour under them.
    static func draw(_ ctx: inout GraphicsContext, _ marks: [Mark], blur: CGFloat = 1.6) {
        func path(_ m: Mark) -> Path {
            var p = Path()
            p.move(to: point(m.angle, m.from))
            p.addLine(to: point(m.angle, m.to))
            return p
        }
        let lit = marks.filter { $0.glow > 0 }
        if !lit.isEmpty {
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: blur))
                for m in lit {
                    layer.stroke(path(m), with: .color(Color(nsColor: m.color.withAlphaComponent(m.color.alphaComponent * m.glow))),
                                 style: StrokeStyle(lineWidth: m.width + 1.2, lineCap: .butt))
                }
            }
        }
        for m in marks {
            ctx.stroke(path(m), with: .color(Color(nsColor: m.color)), style: StrokeStyle(lineWidth: m.width, lineCap: .butt))
        }
    }

    // MARK: the hand

    /// A watch hand from the centre: a short counterweight, a slim shaft, then from `blade` of its
    /// length a lume blade tapering from `base` to a round `end` at `tip`. Without a blade it is
    /// the shaft alone, out to `tip`.
    static func hand(_ ctx: inout GraphicsContext, angle: Double, tip: CGFloat = DialPrint.tip, tail: CGFloat = 13,
                     blade: CGFloat? = 0.3, base: CGFloat = 3.4, end: CGFloat = 2, shaft: CGFloat = 1.3,
                     color: NSColor = ink, opacity: Double = 1) {
        guard opacity > 0 else { return }
        var c = ctx
        c.opacity = opacity
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: .radians(angle))
        let shaftEnd = blade.map { tip * $0 + 1 } ?? tip
        var line = Path()
        line.move(to: .zero)
        line.addLine(to: CGPoint(x: shaftEnd, y: 0))
        c.stroke(line, with: .color(Color(nsColor: color.withAlphaComponent(0.85))), style: StrokeStyle(lineWidth: shaft, lineCap: .butt))
        var weight = Path()
        weight.move(to: CGPoint(x: -tail + shaft, y: 0))
        weight.addLine(to: .zero)
        c.stroke(weight, with: .color(Color(nsColor: color)), style: StrokeStyle(lineWidth: shaft * 2, lineCap: .round))
        guard let blade else { return }
        let b0 = tip * blade
        var p = Path()
        p.move(to: CGPoint(x: b0, y: -base / 2))
        p.addLine(to: CGPoint(x: tip - end / 2, y: -end / 2))
        p.addArc(center: CGPoint(x: tip - end / 2, y: 0), radius: end / 2, startAngle: .radians(-.pi / 2), endAngle: .radians(.pi / 2), clockwise: false)
        p.addLine(to: CGPoint(x: b0, y: base / 2))
        p.addArc(center: CGPoint(x: b0, y: 0), radius: base / 2, startAngle: .radians(.pi / 2), endAngle: .radians(3 * .pi / 2), clockwise: false)
        p.closeSubpath()
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: 2.2))
            layer.fill(p, with: .color(Color(nsColor: color.withAlphaComponent(0.75))))
        }
        c.fill(p, with: .color(Color(nsColor: color)))
    }

    /// The cap over the hands' pivot: white, a dark dot in its middle.
    static func pivot(_ ctx: inout GraphicsContext, color: NSColor = ink, opacity: Double = 1) {
        guard opacity > 0 else { return }
        var c = ctx
        c.opacity = opacity
        let r: CGFloat = 4.2, disc = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.8))
            layer.fill(disc, with: .color(Color(nsColor: color.withAlphaComponent(0.6))))
        }
        c.fill(disc, with: .color(Color(nsColor: color)))
        let d = r * 0.34
        c.fill(Path(ellipseIn: CGRect(x: center.x - d, y: center.y - d, width: 2 * d, height: 2 * d)), with: .color(Color(nsColor: background)))
    }

    /// The small inward triangle just outside the track marking where a quota would be had it been
    /// used evenly.
    static func pace(_ ctx: inout GraphicsContext, angle: Double) {
        var p = Path()
        p.move(to: point(angle, outer + 3))
        p.addLine(to: point(angle - 0.028, outer + 9))
        p.addLine(to: point(angle + 0.028, outer + 9))
        p.closeSubpath()
        ctx.fill(p, with: .color(.white.opacity(0.55)))
    }

    // MARK: text

    /// A light figure with tabular digits, as on every card.
    static func figureFont(_ size: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .light) }

    /// The ink of a run of text, x from its pen position, y up from its baseline.
    static func inkBounds(_ s: String, _ font: NSFont, kern: CGFloat = 0) -> CGRect {
        CTLineGetBoundsWithOptions(line(s, font, .white, kern: kern), .useGlyphPathBounds)
    }

    static func advance(_ s: String, _ font: NSFont, kern: CGFloat = 0) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(s, font, .white, kern: kern), nil, nil, nil))
    }

    private static func line(_ s: String, _ font: NSFont, _ color: NSColor, kern: CGFloat) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .kern: kern,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
    }

    /// Draws one line of text with its pen at `x` on `baseline`.
    static func text(_ ctx: inout GraphicsContext, _ s: String, _ font: NSFont, _ color: NSColor,
                     x: CGFloat, baseline: CGFloat, kern: CGFloat = 0) {
        let run = line(s, font, color, kern: kern)
        ctx.withCGContext { cg in
            cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            cg.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(run, cg)
        }
    }

    /// A light figure and its unit, the pair centred on what is actually drawn: the unit at 0.4 of
    /// the size and 40% of the figure's colour, on the baseline, a fixed 0.06 of the size after the
    /// last digit's ink. Returns the ink's frame, for what is laid out around it.
    @discardableResult
    static func figure(_ ctx: inout GraphicsContext, _ s: String, unit: String?, centerX: CGFloat, capTop: CGFloat,
                       size: CGFloat = DialPrint.figureSize, color: NSColor = ink, unitColor: NSColor? = nil) -> CGRect {
        let big = figureFont(size), kern = -size * 0.025, baseline = capTop + big.capHeight
        let small = NSFont.systemFont(ofSize: size * 0.4)
        let digits = inkBounds(s, big, kern: kern)
        let unitInk = unit.map { inkBounds($0, small) }
        let unitX = digits.maxX + size * 0.06 - (unitInk?.minX ?? 0)
        let right = unitInk.map { unitX + $0.maxX } ?? digits.maxX
        let x0 = centerX - (digits.minX + right) / 2
        haloed(&ctx) { c in
            text(&c, s, big, color, x: x0, baseline: baseline, kern: kern)
            if let unit {
                text(&c, unit, small, unitColor ?? color.withAlphaComponent(color.alphaComponent * 0.4), x: x0 + unitX, baseline: baseline)
            }
        }
        return CGRect(x: x0 + digits.minX, y: capTop, width: right - digits.minX, height: big.capHeight)
    }

    static var lineFont: NSFont { .systemFont(ofSize: 12, weight: .medium) }

    /// The line under the figure, 12pt at 45%, the group centred: an optional symbol before it (the
    /// clock's location mark) and an optional chevron after it (down for a choice, or a side for a
    /// turn). Returns the group's frame, for its click area.
    @discardableResult
    static func caption(_ ctx: inout GraphicsContext, _ s: String, symbol: String? = nil, chevron: Chevron? = nil,
                        centerX: CGFloat = center.x, baseline: CGFloat = DialPrint.lineBaseline,
                        color: NSColor = ink.withAlphaComponent(0.45)) -> CGRect {
        let width = advance(s, lineFont)
        let lead: CGFloat = symbol == nil ? 0 : 12, trail: CGFloat = chevron == nil ? 0 : 11
        let x = centerX - (lead + width + trail) / 2 + lead
        let mid = baseline - lineFont.capHeight / 2
        haloed(&ctx) { c in
            if let symbol {
                drawSymbol(&c, symbol, size: 8.5, color: ink.withAlphaComponent(0.4), at: CGPoint(x: x - 8, y: mid))
            }
            text(&c, s, lineFont, color, x: x, baseline: baseline)
            if let chevron {
                self.chevron(&c, chevron, at: CGPoint(x: x + width + 6.5, y: mid + (chevron == .down ? 0.5 : 0)))
            }
        }
        return CGRect(x: x - lead, y: baseline - lineFont.ascender, width: lead + width + trail,
                      height: lineFont.ascender - lineFont.descender)
    }

    enum Chevron { case down, forward, back }

    /// Draws with a thin edge of the card's colour round it, so a hand passing under the figures,
    /// as a watch's hand passes over its date, never cuts them.
    static func haloed(_ ctx: inout GraphicsContext, _ body: (inout GraphicsContext) -> Void) {
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: Color(nsColor: background), radius: 1.5))
            layer.addFilter(.shadow(color: Color(nsColor: background), radius: 1.5))
            body(&layer)
        }
    }

    static func chevron(_ ctx: inout GraphicsContext, _ kind: Chevron, at c: CGPoint, color: NSColor = ink.withAlphaComponent(0.32)) {
        let s: CGFloat = 2.6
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
        ctx.stroke(p, with: .color(Color(nsColor: color)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
    }

    /// An SF Symbol centred at `at`.
    static func drawSymbol(_ ctx: inout GraphicsContext, _ name: String, size: CGFloat, weight: Font.Weight = .semibold,
                           color: NSColor, at: CGPoint) {
        let symbol = ctx.resolve(Text(Image(systemName: name)).font(.system(size: size, weight: weight))
            .foregroundStyle(Color(nsColor: color)))
        ctx.draw(symbol, at: at, anchor: .center)
    }

    /// Text bent along a circle round the centre, centred on angle `mid`, upright at the top and
    /// reading clockwise.
    static func curved(_ ctx: inout GraphicsContext, _ s: String, _ font: NSFont, _ color: NSColor,
                       mid: Double, radius: CGFloat, kern: CGFloat = 0.6) {
        let chars = s.map { String($0) }, widths = chars.map { advance($0, font) + kern }
        let total = widths.reduce(0, +) - kern
        var at = mid - Double(total / radius) / 2
        for (ch, w) in zip(chars, widths) {
            let a = at + Double((w - kern) / 2 / radius), p = point(a, radius)
            var c = ctx
            c.translateBy(x: p.x, y: p.y)
            c.rotate(by: .radians(a + .pi / 2))
            text(&c, ch, font, color, x: -(w - kern) / 2, baseline: font.capHeight / 2)
            at += Double(w / radius)
        }
    }
}
