import AppKit

/// The menu bar glyph: a ladder of five rungs per provider, each in its own place (Claude, Codex,
/// Antigravity), lit from the bottom for what is left of its tightest window. A provider with
/// nothing to show keeps its place, faint, so the glyph looks the same in every state; before the
/// first reading, or with none signed in, all three are faint.
nonisolated struct QuotaGlyph: Equatable {
    static let rungs = 5
    static let rungWidth: CGFloat = 4.5
    static let rungHeight: CGFloat = 1.5
    static let rungGap: CGFloat = 1.5
    static let gap: CGFloat = 2.5
    static let height: CGFloat = 14
    static let unlit: CGFloat = 0.26
    static let absent: CGFloat = 0.14

    /// Rungs lit per provider in card order, nil where it has nothing to show; it redraws only
    /// when one of these changes.
    let lit: [Int?]

    init(remaining: [Double?]) {
        lit = remaining.map { $0.map { QuotaBoard.litDots($0, of: Self.rungs) } }
    }

    var size: NSSize {
        let n = CGFloat(QuotaProvider.allCases.count)
        return NSSize(width: n * Self.rungWidth + (n - 1) * Self.gap, height: Self.height)
    }

    func image() -> NSImage {
        let lit = lit
        let image = NSImage(size: size, flipped: false) { _ in
            for i in QuotaProvider.allCases.indices {
                let on = i < lit.count ? lit[i] : nil
                let x = CGFloat(i) * (Self.rungWidth + Self.gap)
                for k in 0..<Self.rungs {
                    // Whole pixels at 2x: rungs and gaps 3 px, from 1 px above the bottom.
                    let rung = NSRect(x: x, y: 0.5 + CGFloat(k) * (Self.rungHeight + Self.rungGap),
                                      width: Self.rungWidth, height: Self.rungHeight)
                    let alpha = on.map { k < $0 ? 1 : Self.unlit } ?? Self.absent
                    NSColor.black.withAlphaComponent(alpha).setFill()
                    NSBezierPath(roundedRect: rung, xRadius: Self.rungHeight / 2, yRadius: Self.rungHeight / 2).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
