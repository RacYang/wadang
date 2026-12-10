import AppKit
import SwiftUI

/// Which ring the quota card shows: the providers, or one provider's parts. `face` stays on the
/// last provider opened, so the ring can turn back from it.
@MainActor @Observable
final class QuotaCardState {
    private(set) var expanded: QuotaProvider?
    private(set) var face: QuotaProvider?

    func open(_ provider: QuotaProvider) {
        face = provider
        expanded = provider
    }

    func close() { expanded = nil }

    /// Back to the providers at once, as the card closes.
    func reset() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { expanded = nil }
    }
}

/// The quota card bound to the live monitor; it is redrawn every half minute while open, since
/// what is shown moves with time.
struct QuotaPanel: View {
    let monitor: QuotaMonitor
    let visibility: CardVisibility
    let state: QuotaCardState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 30, paused: !visibility.isShown)) { _ in
            // The clock itself, not the timeline's date: that one is old for a moment after a pause.
            let now = Date.now
            QuotaDialContent(board: QuotaBoard(readings: monitor.ledger.readings, now: now, providers: monitor.providers),
                             now: now, face: state.face, turn: state.expanded == nil ? 0 : 1) { provider in
                if state.expanded == nil, let provider { state.open(provider) } else { state.close() }
            }
            .animation(reduceMotion ? nil : .timingCurve(0.37, 0, 0.63, 1, duration: 0.8), value: state.expanded)
        }
    }
}

/// The quota card drawn from a board at a moment, so every state can be rendered without live data.
///
/// A dial in the shared printing (`DialPrint`) with no hand: several hands on one pivot read as a
/// time. The track is cut into a part per provider shown, clockwise Claude, Codex, Antigravity,
/// each lit up to what is left of its tightest quota, its name bent along its inner side and its
/// figure just inside its middle. The small triangle outside a part is where it would be had the
/// quota been spread evenly to the reset; a part used faster than that turns amber, a part used
/// up shows its ticks in faint amber, an old reading is dim, and a provider with nothing to show
/// keeps its part, faint, with a dash for its figure. With one provider the whole track is its, its
/// figure at six o'clock with its name under it. The AI sparkle sits in the ring's opening.
///
/// Tapping a provider's figure turns the same track into its parts, the way the battery card turns
/// to where the power goes: the ticks change over from the 0% end, the old figures fade out and the
/// new ones in. Tapping a figure again, or Escape, turns back.
struct QuotaDialContent: View, Animatable {
    let board: QuotaBoard
    let now: Date
    /// The provider whose parts the turned ring shows.
    var face: QuotaProvider? = nil
    /// How far the ring has turned from the providers (0) to `face`'s parts (1).
    var turn = 0.0
    /// A tap on the providers' ring names the provider; on the parts' ring it is nil. Nil for still renders.
    var onTap: ((QuotaProvider?) -> Void)? = nil

    nonisolated var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    var body: some View {
        let turned = face.flatMap { board.parts[$0] }
        let t = turned == nil ? 0 : min(1, max(0, turn))
        let main = Ring(segments: board.segments, caption: board.segments.count == 1 ? board.segments[0].name : nil)
        let parts = turned.map { Ring(segments: $0, caption: face?.name) }
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                // The ticks change over one after another from the 0% end.
                let sweep = min(1, max(0, t * 1.25 - 0.1))
                draw(&ctx, main, track: sweep...1, figures: max(0, 1 - 2 * t),
                     chevron: board.segments.count == 1 && board.expandable.contains(board.providers[0]) ? .forward : nil)
                if let parts { draw(&ctx, parts, track: 0...sweep, figures: max(0, 2 * t - 1), chevron: .back) }
                DialPrint.drawSymbol(&ctx, "sparkle", size: 12, color: .white.withAlphaComponent(0.3),
                                     at: CGPoint(x: DialPrint.center.x, y: DialPrint.openingY))
            }
            .accessibilityHidden(true)
            if let onTap {
                if t < 0.5 {
                    ForEach(Array(board.providers.enumerated()), id: \.offset) { i, provider in
                        if board.expandable.contains(provider) {
                            target(main.figureFrame(i, now: now), label: "展开 \(provider.name)") { onTap(provider) }
                        }
                    }
                } else if let parts {
                    ForEach(parts.segments.indices, id: \.self) { i in
                        target(parts.figureFrame(i, now: now), label: "收起") { onTap(nil) }
                    }
                    if parts.segments.count > 1 {
                        target(parts.captionFrame, label: "收起") { onTap(nil) }
                    }
                }
            }
        }
        .frame(width: Card.size.width, height: Card.size.height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(QuotaText.accessibility(t > 0.5 ? (turned ?? board.segments) : board.segments))
    }

    private func target(_ frame: CGRect, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .frame(width: frame.width + 16, height: frame.height + 16)
            .position(x: frame.midX, y: frame.midY)
            .accessibilityLabel(label)
    }

    // MARK: the ring

    /// A ring of parts laid round the track: their angles, ticks, and where their figures go.
    struct Ring {
        let segments: [QuotaBoard.Segment]
        /// Under a lone figure at six o'clock.
        let caption: String?

        static let gap = 9.0 * .pi / 180

        var span: Double {
            (DialPrint.end - DialPrint.start - Double(segments.count - 1) * Self.gap) / Double(segments.count)
        }
        func start(_ i: Int) -> Double { DialPrint.start + Double(i) * (span + Self.gap) }
        /// 20 steps a part; a lone part has the whole track in 50.
        var steps: Int { segments.count == 1 ? 50 : 20 }
        /// Smaller figures once the parts get narrow.
        var figureSize: CGFloat { segments.count == 1 ? DialPrint.figureSize : segments.count <= 3 ? 26 : 20 }

        /// The figure's centre: just inside the middle of its part, or at six o'clock when alone.
        func figureCenter(_ i: Int) -> CGPoint {
            guard segments.count > 1 else {
                return CGPoint(x: DialPrint.center.x, y: DialPrint.figureTop + DialPrint.figureFont(figureSize).capHeight / 2)
            }
            return DialPrint.point(start(i) + span / 2, 52)
        }

        func figureText(_ i: Int, now: Date) -> (String, String?)? {
            guard let window = segments[i].window?.current(at: now) else { return nil }
            return (QuotaText.percent(window.remaining), "%")
        }

        func figureFrame(_ i: Int, now: Date) -> CGRect {
            let c = figureCenter(i), font = DialPrint.figureFont(figureSize)
            let width = figureText(i, now: now).map { DialPrint.advance($0.0, font) + figureSize * 0.45 } ?? 20
            return CGRect(x: c.x - width / 2, y: c.y - font.capHeight / 2, width: width, height: font.capHeight)
        }

        var captionFrame: CGRect {
            let font = DialPrint.lineFont, s = caption ?? ""
            let width = DialPrint.advance(s, font) + 11
            return CGRect(x: DialPrint.center.x - width / 2, y: DialPrint.lineBaseline - font.ascender,
                          width: width, height: font.ascender - font.descender)
        }
    }

    /// Draws `ring`: its ticks only within `track` (a share of the whole track, for the turn), its
    /// names, pace marks and figures at `figures` opacity.
    private func draw(_ ctx: inout GraphicsContext, _ ring: Ring, track: ClosedRange<Double>, figures: Double,
                      chevron: DialPrint.Chevron?) {
        guard track.upperBound > track.lowerBound || figures > 0 else { return }
        var marks: [DialPrint.Mark] = []
        let n = ring.steps
        for (i, segment) in ring.segments.enumerated() {
            let a0 = ring.start(i)
            let window = segment.window?.current(at: now)
            let behind = window?.isBehind(at: now) ?? false
            for k in 0...n {
                let t = Double(k) / Double(n), a = a0 + ring.span * t, major = k % 5 == 0
                let place = (a - DialPrint.start) / (DialPrint.end - DialPrint.start)
                guard track.contains(place) else { continue }
                guard let window else {
                    marks.append(DialPrint.mark(a, major: major, color: .white.withAlphaComponent(0.14)))
                    continue
                }
                if window.isEmpty {
                    marks.append(DialPrint.mark(a, major: major, color: DialPrint.amber.withAlphaComponent(0.42)))
                } else if t <= window.remaining + 1e-9 {
                    let tone = behind ? DialPrint.amber : .white
                    marks.append(DialPrint.mark(a, major: major, color: tone.withAlphaComponent(segment.stale ? 0.5 : 1),
                                                glow: segment.stale ? 0 : 0.85))
                } else {
                    marks.append(DialPrint.unlit(a, major: major))
                }
            }
        }
        if track.upperBound > track.lowerBound {
            var c = ctx
            // The hairlines follow the ticks round, a part at a time.
            for i in ring.segments.indices {
                let a0 = ring.start(i), a1 = a0 + ring.span
                let lo = max(a0, DialPrint.angle(track.lowerBound)), hi = min(a1, DialPrint.angle(track.upperBound))
                if hi > lo { DialPrint.hairlines(&c, from: lo, to: hi) }
            }
            DialPrint.draw(&c, marks)
        }
        guard figures > 0 else { return }
        var c = ctx
        c.opacity = figures
        for (i, segment) in ring.segments.enumerated() {
            let a0 = ring.start(i), window = segment.window?.current(at: now)
            let behind = window?.isBehind(at: now) ?? false
            if let window, !window.isEmpty, let pace = window.pace(at: now) {
                DialPrint.pace(&c, angle: a0 + ring.span * pace)
            }
            if ring.segments.count > 1 {
                DialPrint.curved(&c, segment.name, .systemFont(ofSize: 9, weight: .semibold),
                                 behind ? DialPrint.amber.withAlphaComponent(0.75) : .white.withAlphaComponent(0.36),
                                 mid: a0 + ring.span / 2, radius: DialPrint.inner - 17)
            }
            let center = ring.figureCenter(i), font = DialPrint.figureFont(ring.figureSize)
            if let (figure, unit) = ring.figureText(i, now: now), let window {
                let tone: NSColor = behind || window.isEmpty ? DialPrint.amber : .white
                DialPrint.figure(&c, figure, unit: unit, centerX: center.x, capTop: center.y - font.capHeight / 2,
                                 size: ring.figureSize, color: tone.withAlphaComponent(segment.stale ? 0.5 : 1))
            } else {
                c.fill(Path(roundedRect: CGRect(x: center.x - 7, y: center.y - 0.5, width: 14, height: 1), cornerRadius: 0.5),
                       with: .color(.white.opacity(0.2)))
            }
        }
        if let caption = ring.caption {
            DialPrint.caption(&c, caption, chevron: chevron)
        }
    }
}
