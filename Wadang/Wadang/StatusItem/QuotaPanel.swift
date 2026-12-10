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
            QuotaCardContent(readings: monitor.ledger.readings, now: .now, expanded: state.expanded) { provider in
                state.expanded = state.expanded == provider ? nil : provider
            }
        }
    }
}

/// The card drawn from readings at a moment, so every state can be rendered without live data.
///
/// Two columns: what is left as a light figure on the left; on the right the provider's name (and,
/// at the right end, the part its row shows), a line of dots and its note, the same "which window ·
/// when it fills" in every state. A provider that splits its quota has a chevron and, opened, lists
/// its parts under its row, smaller, on the same columns, tied by a hairline. Every row has the
/// same 20 dots, so rows compare by count: lit dots are what is left, amber when it goes faster
/// than time; a window used up shows its dots as amber rings; the triangle is where it would be
/// had use been spread evenly to the reset. Only providers with a reading have a row; before the
/// first reading, or with none signed in, each keeps a blank row. The card is as tall as its rows.
struct QuotaCardContent: View {
    let readings: [QuotaProvider: QuotaReading]
    let now: Date
    var expanded: QuotaProvider?
    var onToggle: ((QuotaProvider) -> Void)?

    static let amber = Color(red: 1, green: 159 / 255, blue: 10 / 255)

    /// Figures start at `figureX`; names, dots and notes run from `textX` to `rightX`; the hairline
    /// tying a provider's parts runs at `tieX`, between the two.
    private enum Grid {
        static let figureX: CGFloat = 24, textX: CGFloat = 98, rightX: CGFloat = 276, tieX: CGFloat = 90
        static let dots = 20
    }

    var body: some View {
        let board = QuotaBoard(readings: readings, now: now, expanded: expanded)
        Canvas { ctx, _ in
            if board.lines.isEmpty {
                drawPlaceholders(&ctx)
            } else {
                drawLines(&ctx, board)
            }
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
                // Parts folded away, said like a note: which, then how they stand.
                Self.text(&ctx, line.name.isEmpty ? line.note : "\(line.name) · \(line.note)",
                          .system(size: 10.5, weight: .medium), .white.opacity(0.3),
                          at: CGPoint(x: Grid.textX, y: y), width: Grid.rightX - Grid.textX)
            }
            if line.kind == .main { tieTop = y + line.block + 3 }
            // A hairline ties a provider's parts to its row.
            if line.kind != .main, next?.kind != .sub, next?.kind != .folded, let top = tieTop {
                var tie = Path()
                tie.move(to: CGPoint(x: Grid.tieX, y: top))
                tie.addLine(to: CGPoint(x: Grid.tieX, y: tieEnd))
                ctx.stroke(tie, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
            if line.endsGroup, next != nil { separator(&ctx, y: y + line.block + QuotaBoard.groupGap / 2) }
            y += line.height
        }
    }

    /// A finer line parts the providers.
    private func separator(_ ctx: inout GraphicsContext, y: CGFloat) {
        ctx.fill(Path(CGRect(x: 22, y: y - 0.25, width: 256, height: 0.5)), with: .color(.white.opacity(0.07)))
    }

    /// A blank row per provider: its name, dim, a dash for the figure and a faint guide for the dots.
    private func drawPlaceholders(_ ctx: inout GraphicsContext) {
        var y = QuotaBoard.linesTop
        for (i, provider) in QuotaProvider.allCases.enumerated() {
            if i > 0 { separator(&ctx, y: y - QuotaBoard.groupGap / 2) }
            Self.text(&ctx, provider.name, .system(size: 13, weight: .semibold), .white.opacity(0.3), at: CGPoint(x: Grid.textX, y: y))
            let dotsY = y + 25
            ctx.fill(Path(roundedRect: CGRect(x: Grid.figureX + 1, y: dotsY - 0.5, width: 14, height: 1), cornerRadius: 0.5),
                     with: .color(.white.opacity(0.2)))
            let pitch = (Grid.rightX - Grid.textX) / CGFloat(Grid.dots - 1)
            for j in 0..<Grid.dots {
                let c = CGPoint(x: Grid.textX + CGFloat(j) * pitch, y: dotsY)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.1, y: c.y - 1.1, width: 2.2, height: 2.2)), with: .color(.white.opacity(0.14)))
            }
            y += QuotaBoard.mainBlock + QuotaBoard.groupGap
        }
    }

    /// A provider's row, or a part's (smaller and dimmer), on the two columns: the figure, the name
    /// with the chevron of one that opens and the part it shows, the dots with the pace mark, and
    /// the note. Returns the dots' middle.
    private func drawRow(_ ctx: inout GraphicsContext, _ line: QuotaBoard.Line, _ window: QuotaWindow,
                         y: CGFloat, sub: Bool, chevron open: Bool?) -> CGFloat {
        let behind = window.isBehind(at: now), empty = window.isEmpty
        let tone = behind || empty ? Self.amber : .white
        let x0 = Grid.textX, x1 = Grid.rightX
        let dotsY = y + (sub ? 20 : 25), r: CGFloat = sub ? 2.1 : 2.5
        let fade = line.stale ? 0.55 : 1

        // The name, the chevron of a provider that opens, and the part a provider's row shows.
        let nameSize: CGFloat = sub ? 11.5 : 13
        let nameFont = NSFont.systemFont(ofSize: nameSize, weight: sub ? .medium : .semibold)
        let tag = line.tag.map {
            Self.text(&ctx, $0, .system(size: 11, weight: .medium), .white.opacity(0.4),
                      at: CGPoint(x: x1, y: y + (nameFont.ascender - NSFont.systemFont(ofSize: 11).ascender)), anchor: .topTrailing)
        } ?? .zero
        let name = Self.text(&ctx, line.name, .system(size: nameSize, weight: sub ? .medium : .semibold),
                             .white.opacity(sub ? 0.66 : 0.88), at: CGPoint(x: x0, y: y),
                             width: x1 - x0 - 14 - (tag.width > 0 ? tag.width + 10 : 0))
        if let open {
            let c = CGPoint(x: x0 + name.width + 8, y: y + 8.5)
            var mark = Path()
            if open {
                mark.move(to: CGPoint(x: c.x - 2.4, y: c.y - 1.2))
                mark.addLine(to: CGPoint(x: c.x, y: c.y + 1.2))
                mark.addLine(to: CGPoint(x: c.x + 2.4, y: c.y - 1.2))
            } else {
                mark.move(to: CGPoint(x: c.x - 1.2, y: c.y - 2.4))
                mark.addLine(to: CGPoint(x: c.x + 1.2, y: c.y))
                mark.addLine(to: CGPoint(x: c.x - 1.2, y: c.y + 2.4))
            }
            ctx.stroke(mark, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }

        // The figure, light, its caps from the name's cap line, the unit on its baseline.
        let size: CGFloat = sub ? 19 : 30
        let big = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .light), unit = NSFont.systemFont(ofSize: size * 0.42)
        let capTop = y + nameFont.ascender - nameFont.capHeight
        let top = capTop - (big.ascender - big.capHeight)
        let figure = Self.text(&ctx, QuotaText.percent(window.remaining), .system(size: size, weight: .light).monospacedDigit(),
                               tone.opacity((behind || empty ? 1 : sub ? 0.8 : 0.95) * fade),
                               at: CGPoint(x: Grid.figureX, y: top), tracking: -size * 0.03)
        Self.text(&ctx, "%", .system(size: size * 0.42), .white.opacity(0.38 * fade),
                  at: CGPoint(x: Grid.figureX + figure.width + 1.5, y: top + big.ascender - unit.ascender))

        // The dots: the same count on every row, so rows compare by count.
        let pitch = (x1 - x0) / CGFloat(Grid.dots - 1)
        let lit = QuotaBoard.litDots(window.remaining, of: Grid.dots)
        func dot(_ j: Int) -> Path {
            let c = CGPoint(x: x0 + CGFloat(j) * pitch, y: dotsY)
            return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        if empty {
            // Used up: the dots stay, as rings, so the row reads as empty rather than missing.
            for j in 0..<Grid.dots {
                let c = CGPoint(x: x0 + CGFloat(j) * pitch, y: dotsY), ring = r - 0.45
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring)),
                           with: .color(Self.amber.opacity(0.42 * fade)), lineWidth: 0.9)
            }
        } else {
            for j in lit..<max(lit, Grid.dots) { ctx.fill(dot(j), with: .color(.white.opacity(0.12))) }
        }
        if lit > 0 {
            let litOpacity = sub && !behind ? 0.72 : 1
            if line.stale {
                // An old reading: the same dots without their glow, dimmed.
                for j in 0..<lit { ctx.fill(dot(j), with: .color(tone.opacity(litOpacity * 0.4))) }
            } else {
                ctx.drawLayer { layer in
                    layer.addFilter(.shadow(color: tone.opacity(sub ? 0.24 : 0.27), radius: sub ? 2.6 : 3.4))
                    for j in 0..<lit { layer.fill(dot(j), with: .color(tone.opacity(litOpacity))) }
                }
            }
        }
        if !empty, let pace = window.pace(at: now) {
            let tip = CGPoint(x: x0 + (x1 - x0) * CGFloat(pace), y: dotsY + r + 2.6)
            var mark = Path()
            mark.move(to: tip)
            mark.addLine(to: CGPoint(x: tip.x - 2.5, y: tip.y + 4.5))
            mark.addLine(to: CGPoint(x: tip.x + 2.5, y: tip.y + 4.5))
            mark.closeSubpath()
            ctx.fill(mark, with: .color(.white.opacity(0.55)))
        }

        // Which window, then when it fills (or how old the reading is).
        Self.text(&ctx, line.note, .system(size: sub ? 10 : 10.5, weight: .medium), .white.opacity(0.3),
                  at: CGPoint(x: x0, y: y + (sub ? 31 : 38)), width: x1 - x0)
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
