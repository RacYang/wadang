import AppKit

/// The menu bar glyph: the card's ring in small, an open ring (the opening at the bottom) in a part
/// per provider shown, clockwise Claude, Codex, Antigravity, each lit for what is left of its
/// tightest window, with the AI sparkle in the middle. A provider with nothing to show keeps its
/// part, faint, so the glyph looks the same in every state; before the first reading, or with none
/// signed in, every part is faint.
nonisolated struct QuotaGlyph: Equatable {
    /// Each part is lit in steps of this many, so it redraws only when a step lights or goes out.
    static let steps = 20
    static let size = NSSize(width: 16, height: 16)
    static let radius: CGFloat = 6.5
    /// As thick as the stroke of the clock's 13pt semibold digits.
    static let lineWidth: CGFloat = 1.9
    /// The open ring looks centred with its middle a little below the image's.
    static let center = CGPoint(x: 8, y: 9.1)
    /// Between parts, a share of the ring's length.
    static let gap = 0.105
    static let unlit: CGFloat = 0.26
    static let absent: CGFloat = 0.14

    /// Steps lit per part in ring order, nil where there is nothing to show.
    let lit: [Int?]

    init(remaining: [Double?]) {
        lit = remaining.map { $0.map { QuotaBoard.litSteps($0, of: Self.steps) } }
    }

    func image() -> NSImage {
        let lit = lit
        let image = NSImage(size: Self.size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext, !lit.isEmpty else { return true }
            let parts = Double(lit.count)
            let gap = lit.count > 1 ? Self.gap : 0, span = (1 - (parts - 1) * gap) / parts
            func angle(_ t: Double) -> CGFloat { CGFloat(DialPrint.start + (DialPrint.end - DialPrint.start) * t) }
            /// A stretch of the ring from `t0` to `t1` (shares of the part), at `alpha`.
            func arc(_ t0: Double, _ t1: Double, from start: Double, alpha: CGFloat, roundStart: Bool, roundEnd: Bool) {
                guard t1 > t0 + 0.0005 else { return }
                let a0 = angle(start + span * t0), a1 = angle(start + span * t1)
                ctx.saveGState()
                ctx.setAlpha(alpha)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineWidth(Self.lineWidth)
                ctx.setLineCap(.butt)
                ctx.addArc(center: Self.center, radius: Self.radius, startAngle: a0, endAngle: a1, clockwise: false)
                ctx.strokePath()
                ctx.setFillColor(NSColor.black.cgColor)
                for (a, round) in [(a0, roundStart), (a1, roundEnd)] where round {
                    let p = CGPoint(x: Self.center.x + Self.radius * cos(a), y: Self.center.y + Self.radius * sin(a))
                    let r = Self.lineWidth / 2
                    ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                }
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
            for (i, on) in lit.enumerated() {
                let start = Double(i) * (span + gap)
                guard let on else {
                    arc(0, 1, from: start, alpha: Self.absent, roundStart: true, roundEnd: true)
                    continue
                }
                let v = Double(on) / Double(Self.steps)
                arc(v, 1, from: start, alpha: Self.unlit, roundStart: v == 0, roundEnd: true)
                arc(0, v, from: start, alpha: 1, roundStart: true, roundEnd: v >= 1)
            }
            Self.drawSparkle()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawSparkle() {
        guard let symbol = NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 6.5, weight: .semibold)) else { return }
        let s = symbol.size
        symbol.draw(in: NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
