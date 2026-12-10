import AppKit
import SwiftUI

/// Which provider's parts the card shows: none when it opens.
@MainActor @Observable
final class QuotaCardState {
    var expanded: QuotaProvider?
}

/// The quota card bound to the live monitor; the times in it move on every half minute while it
/// is open. Clicking a provider's row opens its parts and closes any other's; clicking it again
/// closes them.
struct QuotaPanel: View {
    let monitor: QuotaMonitor
    let visibility: CardVisibility
    let state: QuotaCardState

    var body: some View {
        TimelineView(.animation(minimumInterval: 30, paused: !visibility.isShown)) { _ in
            // The clock itself, not the timeline's date: that one is old for a moment after a pause.
            QuotaCardContent(readings: monitor.ledger.readings, loading: monitor.isLoading, now: .now,
                             expanded: state.expanded) { provider in
                state.expanded = state.expanded == provider ? nil : provider
            }
        }
    }
}

/// The card drawn from readings at a moment, so every state can be rendered without live data.
///
/// One row per provider: its tightest quota as a big figure on the left, and beside it the name, a
/// line of dots and which window refills when. A provider that splits its quota has a chevron and,
/// opened, lists its parts under its row, smaller, tied by a hairline. The card is as tall as its
/// rows. Every row has the same 20 dots, so rows compare by count: lit dots are what is left, amber
/// when it goes faster than time, and the triangle is where it would be had use been spread evenly
/// to the reset.
struct QuotaCardContent: View {
    let readings: [QuotaProvider: QuotaReading]
    var loading = false
    let now: Date
    var expanded: QuotaProvider?
    var onToggle: ((QuotaProvider) -> Void)?

    static let amber = Color(red: 1, green: 159 / 255, blue: 10 / 255)

    /// The figures end at `figureEdge`; a provider's name and dots run from `mainX` to `rightX`, its
    /// parts' from `subX`, the hairline tying them at `tieX`.
    private enum Grid {
        static let figureEdge: CGFloat = 78, mainX: CGFloat = 94, subX: CGFloat = 107, rightX: CGFloat = 276
        static let tieX: CGFloat = 99, dots = 20
    }

    var body: some View {
        let board = QuotaBoard(readings: readings, now: now, expanded: expanded)
        Canvas { ctx, size in
            if board.lines.isEmpty {
                Self.text(&ctx, loading ? "正在读取额度…" : "没有已登录的 Claude Code、Codex 或 Antigravity",
                          .system(size: 12, weight: .medium), .white.opacity(0.5),
                          at: CGPoint(x: size.width / 2, y: size.height / 2), anchor: .center)
                return
            }
            drawLines(&ctx, board)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { location in
            guard let provider = board.provider(atY: location.y), board.expandable.contains(provider) else { return }
            onToggle?(provider)
        }
        .background(Card.background)
        .environment(\.colorScheme, .dark)
        .accessibilityElement()
        .accessibilityLabel(QuotaText.accessibility(board.lines, now: now))
        .accessibilityActions {
            // What a click on a row does, for VoiceOver: the label then reads the opened parts.
            ForEach(QuotaProvider.allCases.filter { board.expandable.contains($0) }, id: \.self) { provider in
                Button(board.expanded == provider ? "收起 \(provider.name)" : "展开 \(provider.name)") {
                    onToggle?(provider)
                }
            }
        }
    }

    // MARK: the rows

    private func drawLines(_ ctx: inout GraphicsContext, _ board: QuotaBoard) {
        var y = QuotaBoard.linesTop
        var tieTop: CGFloat?
        for (i, line) in board.lines.enumerated() {
            let next = i + 1 < board.lines.count ? board.lines[i + 1] : nil
            var tieEnd = y + 7
            if let window = line.window {
                let sub = line.kind == .sub
                tieEnd = drawRow(&ctx, line, window, y: y, sub: sub,
                                 chevron: sub || !board.expandable.contains(line.provider) ? nil : board.expanded == line.provider)
            } else {
                // Parts folded away: what is said of them.
                let name = line.name.isEmpty ? .zero
                    : Self.text(&ctx, line.name, .system(size: 11, weight: .medium), .white.opacity(0.5),
                                at: CGPoint(x: Grid.subX, y: y), width: Grid.rightX - Grid.subX)
                let noteX = Grid.subX + (name.width > 0 ? name.width + 6 : 0)
                Self.text(&ctx, line.note, .system(size: 10.5, weight: .medium), .white.opacity(0.3),
                          at: CGPoint(x: noteX, y: y + 0.5), width: Grid.rightX - noteX)
            }
            if line.kind == .main { tieTop = y + line.block + 3 }
            // A hairline ties a provider's parts to its row.
            if line.kind != .main, next?.kind != .sub, next?.kind != .folded, let top = tieTop {
                var tie = Path()
                tie.move(to: CGPoint(x: Grid.tieX, y: top))
                tie.addLine(to: CGPoint(x: Grid.tieX, y: tieEnd))
                ctx.stroke(tie, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
            // A finer one parts the providers.
            if line.endsGroup, next != nil {
                let at = y + line.block + QuotaBoard.groupGap / 2
                ctx.fill(Path(CGRect(x: 22, y: at - 0.25, width: 256, height: 0.5)), with: .color(.white.opacity(0.08)))
            }
            y += line.height
        }
    }

    /// A provider's row, or a part's (smaller and dimmer): the figure, the name with the chevron of
    /// one that opens, the dots with the pace mark, and the note. Returns the dots' middle.
    private func drawRow(_ ctx: inout GraphicsContext, _ line: QuotaBoard.Line, _ window: QuotaWindow,
                         y: CGFloat, sub: Bool, chevron open: Bool?) -> CGFloat {
        let behind = window.isBehind(at: now)
        let tone = behind ? Self.amber : .white
        let x0 = sub ? Grid.subX : Grid.mainX, x1 = Grid.rightX
        let dotsY = y + (sub ? 20 : 25), r: CGFloat = sub ? 2.2 : 2.7

        // The figure, its caps centred on the dots, the unit hanging at the cap line.
        let size: CGFloat = sub ? 17 : 28, unitSize: CGFloat = sub ? 8.5 : 12
        let big = NSFont.systemFont(ofSize: size, weight: .semibold), unit = NSFont.systemFont(ofSize: unitSize, weight: .semibold)
        let capTop = dotsY - big.capHeight / 2
        let fade = line.stale ? 0.55 : 1
        let sign = Self.text(&ctx, "%", .system(size: unitSize, weight: .semibold),
                             (behind ? Self.amber.opacity(0.7) : .white.opacity(0.42)).opacity(fade),
                             at: CGPoint(x: Grid.figureEdge, y: capTop - (unit.ascender - unit.capHeight)), anchor: .topTrailing)
        Self.text(&ctx, QuotaText.percent(window.remaining), .system(size: size, weight: .semibold).monospacedDigit(),
                  tone.opacity((behind ? 1 : sub ? 0.8 : 0.95) * fade),
                  at: CGPoint(x: Grid.figureEdge - sign.width - (sub ? 1 : 1.5), y: capTop - (big.ascender - big.capHeight)),
                  anchor: .topTrailing, tracking: sub ? 0 : -0.5)

        // The name, with the chevron of a provider that opens.
        let name = Self.text(&ctx, line.name, sub ? .system(size: 11.5, weight: .medium) : .system(size: 13, weight: .semibold),
                             .white.opacity(sub ? 0.66 : 0.88), at: CGPoint(x: x0, y: y), width: x1 - x0 - 14)
        if let open {
            let c = CGPoint(x: x0 + name.width + 8, y: y + 8.5)
            var mark = Path()
            if open {
                mark.move(to: CGPoint(x: c.x - 2.5, y: c.y - 1.25))
                mark.addLine(to: CGPoint(x: c.x, y: c.y + 1.25))
                mark.addLine(to: CGPoint(x: c.x + 2.5, y: c.y - 1.25))
            } else {
                mark.move(to: CGPoint(x: c.x - 1.25, y: c.y - 2.5))
                mark.addLine(to: CGPoint(x: c.x + 1.25, y: c.y))
                mark.addLine(to: CGPoint(x: c.x - 1.25, y: c.y + 2.5))
            }
            ctx.stroke(mark, with: .color(.white.opacity(0.42)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }

        // The dots: the same count on every row, so rows compare by count.
        let pitch = (x1 - x0) / CGFloat(Grid.dots - 1)
        let lit = QuotaBoard.litDots(window.remaining, of: Grid.dots)
        func dot(_ j: Int) -> Path {
            let c = CGPoint(x: x0 + CGFloat(j) * pitch, y: dotsY)
            return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        for j in lit..<max(lit, Grid.dots) { ctx.fill(dot(j), with: .color(.white.opacity(0.09))) }
        if lit > 0 {
            let litOpacity = sub && !behind ? 0.72 : 1
            if line.stale {
                // An old reading: the same dots without their glow, dimmed.
                for j in 0..<lit { ctx.fill(dot(j), with: .color(tone.opacity(litOpacity * 0.4))) }
            } else {
                // SwiftUI's shadow is tighter than Core Graphics' at the same blur: these match the
                // design's 3.2 / 0.7 (2.4 / 0.5 for parts) drawn with Core Graphics.
                ctx.drawLayer { layer in
                    layer.addFilter(.shadow(color: tone.opacity(sub ? 0.26 : 0.3), radius: sub ? 3 : 4))
                    for j in 0..<lit { layer.fill(dot(j), with: .color(tone.opacity(litOpacity))) }
                }
            }
        }
        if let pace = window.pace(at: now) {
            let tip = CGPoint(x: x0 + (x1 - x0) * CGFloat(pace), y: dotsY + r + 2.5)
            var mark = Path()
            mark.move(to: tip)
            mark.addLine(to: CGPoint(x: tip.x - 2.5, y: tip.y + 4.5))
            mark.addLine(to: CGPoint(x: tip.x + 2.5, y: tip.y + 4.5))
            mark.closeSubpath()
            ctx.fill(mark, with: .color(.white.opacity(0.6)))
        }

        // Which window and when it refills, or how old the reading is.
        Self.text(&ctx, line.note, .system(size: sub ? 10 : 10.5, weight: .medium), .white.opacity(0.3),
                  at: CGPoint(x: x0, y: y + (sub ? 32 : 38)), width: x1 - x0)
        return dotsY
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
