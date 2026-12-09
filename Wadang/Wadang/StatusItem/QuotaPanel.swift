import AppKit
import SwiftUI

/// The quota card bound to the live monitor; the times in it move on every half minute while it
/// is open.
struct QuotaPanel: View {
    let monitor: QuotaMonitor
    let visibility: CardVisibility

    var body: some View {
        TimelineView(.animation(minimumInterval: 30, paused: !visibility.isShown)) { _ in
            // The clock itself, not the timeline's date: that one is old for a moment after a pause.
            QuotaCardContent(readings: monitor.ledger.readings, loading: monitor.isLoading, now: .now)
        }
    }
}

/// The card drawn from readings at a moment, so every state can be rendered without live data.
///
/// The big figure is the window furthest behind its pace, with whose it is and, when use runs
/// ahead of time, when it runs out at this rate. Under it each provider has a line, and a provider
/// that splits its quota lists the parts indented under its name, tied by a hairline. Every line
/// has the same 26 dots, so lines compare by count: lit dots are what is left, amber when it goes
/// faster than time, and the triangle is where it would be had use been spread evenly to the reset.
struct QuotaCardContent: View {
    let readings: [QuotaProvider: QuotaReading]
    var loading = false
    let now: Date

    static let amber = Color(red: 1, green: 159 / 255, blue: 10 / 255)

    var body: some View {
        let board = QuotaBoard(readings: readings, now: now)
        Canvas { ctx, _ in
            if board.lines.isEmpty {
                Self.text(&ctx, loading ? "正在读取额度…" : "没有已登录的 Claude Code、Codex 或 Antigravity",
                          .system(size: 12, weight: .medium), .white.opacity(0.5),
                          at: CGPoint(x: Card.size.width / 2, y: Card.size.height / 2), anchor: .center)
                return
            }
            if let hero = board.hero { drawHero(&ctx, hero) }
            drawLines(&ctx, board.lines)
        }
        .frame(width: Card.size.width, height: Card.size.height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
        .accessibilityElement()
        .accessibilityLabel(QuotaText.accessibility(board.lines, now: now))
    }

    // MARK: the big figure

    private func drawHero(_ ctx: inout GraphicsContext, _ hero: QuotaBoard.Hero) {
        let size: CGFloat = 52, unitSize = size * 0.31
        let origin = CGPoint(x: 20, y: 10)
        // From an old reading: dimmed like its line, and how old it is in place of the outlook.
        let stale = hero.staleFor != nil
        let digits = Self.text(&ctx, QuotaText.percent(hero.window.remaining), .system(size: size, weight: .semibold),
                               .white.opacity(stale ? 0.55 : 1), at: origin, tracking: -1.5)
        // The sign hangs from the digits' cap line.
        let big = NSFont.systemFont(ofSize: size, weight: .semibold), unit = NSFont.systemFont(ofSize: unitSize, weight: .semibold)
        let rise = (big.ascender - big.capHeight) - (unit.ascender - unit.capHeight)
        Self.text(&ctx, "%", .system(size: unitSize, weight: .semibold), .white.opacity(0.5),
                  at: CGPoint(x: origin.x + digits.width + 2, y: origin.y + rise))
        let behind = !stale && (hero.window.isBehind(at: now) || (hero.window.isEmpty && !hero.window.isFull))
        Self.text(&ctx, QuotaText.heroTitle(provider: hero.provider, part: hero.part, window: hero.window),
                  .system(size: 12, weight: .medium), .white.opacity(0.45), at: CGPoint(x: 278, y: 24), anchor: .topTrailing)
        Self.text(&ctx, hero.staleFor.map(QuotaText.readAge) ?? QuotaText.outlook(hero.window, now: now), .system(size: 12, weight: .medium),
                  behind ? Self.amber.opacity(0.9) : .white.opacity(0.5), at: CGPoint(x: 278, y: 41), anchor: .topTrailing)
    }

    // MARK: the lines

    private func drawLines(_ ctx: inout GraphicsContext, _ lines: [QuotaBoard.Line]) {
        var y = QuotaBoard.linesTop
        var groupTop: CGFloat?
        for (i, line) in lines.enumerated() {
            let sub = line.kind == .sub || line.kind == .folded
            let x0: CGFloat = sub ? 38 : 24, x1: CGFloat = 276
            let nameFont: Font = sub ? .system(size: 11.5, weight: .medium) : .system(size: 12.5, weight: .semibold)
            /// The name at the left, cut short to `width`; returns where the note starts.
            func drawName(width: CGFloat) -> CGFloat {
                let name = line.name.isEmpty ? .zero
                    : Self.text(&ctx, line.name, nameFont, .white.opacity(sub ? 0.66 : 0.85), at: CGPoint(x: x0, y: y), width: width)
                return x0 + (name.width > 0 ? name.width + 7 : 0)
            }
            // A hairline ties a provider's parts to its name.
            func tie(to bottom: CGFloat) {
                let next = i + 1 < lines.count ? lines[i + 1] : nil
                guard sub, next?.kind != .sub, next?.kind != .folded, let top = groupTop else { return }
                var tie = Path()
                tie.move(to: CGPoint(x: 29, y: top))
                tie.addLine(to: CGPoint(x: 29, y: bottom))
                ctx.stroke(tie, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
            guard let window = line.window else {
                // A provider with no quota of its own (its name), or parts folded away: what is
                // said of the folded parts.
                let noteX = drawName(width: x1 - x0)
                if !line.note.isEmpty {
                    Self.text(&ctx, line.note, .system(size: 10.5, weight: .medium), .white.opacity(0.3),
                              at: CGPoint(x: noteX, y: y + (sub ? 1 : 2)), width: x1 - noteX)
                }
                if line.kind == .heading { groupTop = y + 19 }
                tie(to: y + 8)
                y += line.height
                continue
            }
            if !sub { groupTop = y + 27 }
            let behind = window.isBehind(at: now)
            let tone = behind ? Self.amber : .white

            // The figure at the right, then the name and the note in what room is left.
            let figureSize: CGFloat = sub ? 11.5 : 12.5
            let sign = Self.text(&ctx, "%", .system(size: figureSize, weight: .semibold), .white.opacity(0.42),
                                 at: CGPoint(x: x1, y: y), anchor: .topTrailing)
            let figureOpacity = (behind ? 1 : sub ? 0.78 : 0.92) * (line.stale ? 0.55 : 1)
            let figure = Self.text(&ctx, QuotaText.percent(window.remaining),
                                   .system(size: figureSize, weight: .semibold).monospacedDigit(),
                                   (behind ? Self.amber : .white).opacity(figureOpacity),
                                   at: CGPoint(x: x1 - sign.width, y: y), anchor: .topTrailing)
            let noteX = drawName(width: x1 - sign.width - figure.width - 8 - x0)
            Self.text(&ctx, line.note, .system(size: 10.5, weight: .medium), .white.opacity(0.3),
                      at: CGPoint(x: noteX, y: y + (sub ? 1 : 2)), width: x1 - sign.width - figure.width - 8 - noteX)

            // The dots: the same count on every line, so lines compare by count.
            let dy: CGFloat = sub ? 19 : 21, r: CGFloat = sub ? 2.4 : 2.9, count = 26
            let pitch = (x1 - x0) / CGFloat(count - 1)
            let lit = Int((window.remaining * Double(count)).rounded())
            func dot(_ j: Int) -> Path {
                let c = CGPoint(x: x0 + CGFloat(j) * pitch, y: y + dy)
                return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            for j in lit..<max(lit, count) { ctx.fill(dot(j), with: .color(.white.opacity(0.09))) }
            if lit > 0 {
                let litOpacity = sub && !behind ? 0.72 : 1
                if line.stale {
                    // An old reading: the same dots without their glow, dimmed.
                    for j in 0..<lit { ctx.fill(dot(j), with: .color(tone.opacity(litOpacity * 0.4))) }
                } else {
                    // SwiftUI's shadow is tighter than Core Graphics' at the same blur: these match
                    // the design's 3.2 / 0.7 (2.4 / 0.5 for parts) drawn with Core Graphics.
                    ctx.drawLayer { layer in
                        layer.addFilter(.shadow(color: tone.opacity(sub ? 0.26 : 0.3), radius: sub ? 3 : 4))
                        for j in 0..<lit { layer.fill(dot(j), with: .color(tone.opacity(litOpacity))) }
                    }
                }
            }
            if let pace = window.pace(at: now) {
                let tip = CGPoint(x: x0 + (x1 - x0) * CGFloat(pace), y: y + dy + r + 2.5)
                var mark = Path()
                mark.move(to: tip)
                mark.addLine(to: CGPoint(x: tip.x - 2.5, y: tip.y + 4.5))
                mark.addLine(to: CGPoint(x: tip.x + 2.5, y: tip.y + 4.5))
                mark.closeSubpath()
                ctx.fill(mark, with: .color(.white.opacity(0.6)))
            }
            tie(to: y + dy)
            y += line.height
        }
    }

    /// Draws one line of text and returns its size. With `width`, a longer text ends in "…".
    @discardableResult
    private static func text(_ ctx: inout GraphicsContext, _ string: String, _ font: Font, _ color: Color,
                             at point: CGPoint, anchor: UnitPoint = .topLeading, tracking: CGFloat = 0,
                             width: CGFloat? = nil) -> CGSize {
        func resolve(_ s: String) -> GraphicsContext.ResolvedText {
            ctx.resolve(Text(s).font(font).tracking(tracking).foregroundStyle(color))
        }
        var resolved = resolve(string)
        var size = resolved.measure(in: CGSize(width: 1000, height: 200))
        if let width, size.width > width {
            var shorter = string
            repeat {
                shorter.removeLast()
                resolved = resolve(shorter.trimmingCharacters(in: .whitespaces) + "…")
                size = resolved.measure(in: CGSize(width: 1000, height: 200))
            } while size.width > width && !shorter.isEmpty
            guard !shorter.isEmpty else { return .zero }
        }
        ctx.draw(resolved, at: point, anchor: anchor)
        return size
    }
}
