import AppKit
import SwiftUI

/// The AI quota as a scale cut into one part per provider, clockwise Claude, Codex, Antigravity,
/// with no hand: each part lit up to what is left of its tightest window, its figure and name by
/// it. In the middle a gray triangle marks what would be left had it been used evenly. On a side
/// there is one provider, the one with the least left, on a `SideDial`. Drilled into a provider, the same
/// scale is cut into that provider's windows.
///
/// A part used faster than time passes, or used up, is in the accent. An old reading is gray, and
/// claims nothing: no accent either.
nonisolated struct QuotaGauge: Sendable {
    let segments: [QuotaBoard.Segment]
    let now: Date

    /// Where the parts and their ticks fall on the scale: 10° between parts, a tick about every 4°.
    struct Scale: Equatable, Sendable {
        static let gap = 10.0
        let count: Int

        var span: Double { (Print.sweep - Double(count - 1) * Self.gap) / Double(count) }
        var steps: Int { Int((span / 4).rounded()) }
        func start(_ part: Int) -> Double { Print.start + Double(part) * (span + Self.gap) }
        func middle(_ part: Int) -> Double { start(part) + span / 2 }

        /// How many of a part's `steps + 1` ticks are lit: none once used up, one for anything left.
        func lit(_ window: QuotaWindow) -> Int {
            window.isEmpty ? 0 : Int((window.remaining * Double(steps) + 1e-9).rounded(.down)) + 1
        }
    }

    private func window(_ segment: QuotaBoard.Segment) -> QuotaWindow? { segment.window?.current(at: now) }

    private func color(_ segment: QuotaBoard.Segment, _ palette: Palette) -> NSColor {
        guard let window = window(segment), !segment.stale else { return palette.gray }
        return window.needsAttention(at: now) ? palette.accent : palette.ink
    }

    private func drawScale(_ ctx: GraphicsContext, _ scale: Scale, palette: Palette) {
        var ticks: [Print.Tick] = []
        for (i, segment) in segments.enumerated() {
            let lit = window(segment).map(scale.lit) ?? 0, color = color(segment, palette)
            for k in 0...scale.steps {
                let degrees = scale.start(i) + scale.span * Double(k) / Double(scale.steps)
                ticks.append(k < lit
                    ? Print.Tick(degrees: degrees, from: 0.855, width: 1.4, color: color)
                    : Print.Tick(degrees: degrees, from: 0.915, width: 0.6, color: palette.gray))
            }
        }
        Print.ticks(ctx, ticks, radius: Seat.center.radius)
    }

    // MARK: in the middle

    private var scale: Scale { Scale(count: segments.count) }

    /// The line at the bottom that leads back from a provider's windows; nil on the providers' face.
    func drawCenter(_ ctx: GraphicsContext, back: String?, palette: Palette) {
        let scale = scale
        drawScale(ctx, scale, palette: palette)
        for (i, segment) in segments.enumerated() {
            if let window = window(segment), !window.isEmpty, let pace = window.pace(at: now) {
                Print.marker(ctx, scale.start(i) + scale.span * pace, radius: Seat.center.radius, color: palette.gray)
            }
        }
        for spot in spots(palette) {
            spot.figure.draw(ctx, centerX: spot.center.x, baseline: spot.center.y + spot.figureBaseline)
            spot.name.draw(ctx, centerX: spot.center.x, baseline: spot.center.y + spot.nameBaseline)
        }
        if let back {
            let line = Self.backLine(back, palette)
            Print.chevron(ctx, .back, at: CGPoint(x: line.x - 5.3, y: 55.4), size: 3, width: 1.1, color: palette.ink)
            line.run.draw(ctx, x: line.x, baseline: 58.7)
        }
    }

    /// A part's figure over its name, the pair centred by the middle of its part.
    private struct Spot {
        let center: CGPoint
        let figure: Print.Run
        let name: Print.Run
        let figureBaseline: CGFloat
        let nameBaseline: CGFloat
        var width: CGFloat { max(figure.width, name.width) }
    }

    private func spots(_ palette: Palette) -> [Spot] {
        let crowded = segments.count > 3
        let texts = segments.map { segment in
            (figure: Print.figure(window(segment).map { QuotaText.percent($0.remaining) } ?? "–", size: crowded ? 17 : 20, color: color(segment, palette)),
             name: Print.label(segment.name, size: 8.5, color: palette.gray, within: 54))
        }
        let centers = Print.labelSpots(segments.indices.map(scale.middle), radius: segments.count == 1 ? 35 : crowded ? 49 : 43,
                                       widths: texts.map { max($0.figure.width, $0.name.width) })
        return zip(centers, texts).map {
            Spot(center: $0, figure: $1.figure, name: $1.name, figureBaseline: 1, nameBaseline: crowded ? 12.1 : 14.1)
        }
    }

    /// Where a click opens each part.
    var figureFrames: [CGRect] {
        spots(.light).map { CGRect(x: $0.center.x - $0.width / 2, y: $0.center.y - 14, width: $0.width, height: 29) }
    }

    private static func backLine(_ name: String, _ palette: Palette) -> (run: Print.Run, x: CGFloat) {
        let run = Print.label(name, size: 9.5, color: palette.ink)
        return (run, -(9.5 + run.width) / 2 + 9.5)
    }

    static func backFrame(_ name: String) -> CGRect {
        let line = backLine(name, .light)
        return CGRect(x: line.x - 9.5, y: 49, width: line.run.width + 9.5, height: 13)
    }

    // MARK: on a side

    func drawSide(_ ctx: GraphicsContext, seat: Seat, palette: Palette) {
        let least = segments.filter { window($0) != nil }.min { window($0)!.remaining < window($1)!.remaining }
        let color = least.map { color($0, palette) } ?? palette.gray
        if let least, let window = window(least) {
            SideDial(seat: seat, level: window.isEmpty ? nil : window.remaining, color: color).draw(ctx, palette: palette)
            Print.percent(ctx, QuotaText.percent(window.remaining), size: SideDial.percentSize, centerX: 0, baseline: SideDial.figureBaseline,
                          color: color, gray: palette.gray)
        } else {
            SideDial(seat: seat, level: nil, color: color).draw(ctx, palette: palette)
            Print.figure("–", size: SideDial.percentSize, color: color).draw(ctx, centerX: 0, baseline: SideDial.figureBaseline)
        }
        Print.label(least?.name ?? "额度", size: 9, color: palette.gray).draw(ctx, centerX: 0, baseline: SideDial.nameBaseline)
    }
}
