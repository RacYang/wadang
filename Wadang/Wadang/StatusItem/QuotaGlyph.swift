import AppKit

/// The menu bar glyph: rows of five dots, lit for what is left, dim for what is used. Before the
/// first reading it is three dim rows.
struct QuotaGlyph: Equatable {
    static let columns = 5
    static let pitch = CGSize(width: 4, height: 4.5)
    static let radius: CGFloat = 1.25
    static let dim: CGFloat = 0.28

    /// Lit dots per row.
    let rows: [Int]

    private var shownRows: [Int] { rows.isEmpty ? [0, 0, 0] : rows }

    /// Tight around the dots, so the menu bar centres them in the item.
    var size: NSSize {
        NSSize(width: CGFloat(Self.columns - 1) * Self.pitch.width + 2 * Self.radius,
               height: CGFloat(shownRows.count - 1) * Self.pitch.height + 2 * Self.radius)
    }

    func image() -> NSImage {
        let rows = shownRows
        let image = NSImage(size: size, flipped: true) { _ in
            for (r, lit) in rows.enumerated() {
                for c in 0..<Self.columns {
                    let center = CGPoint(x: Self.radius + CGFloat(c) * Self.pitch.width,
                                         y: Self.radius + CGFloat(r) * Self.pitch.height)
                    NSColor.black.withAlphaComponent(c < lit ? 1 : Self.dim).setFill()
                    NSBezierPath(ovalIn: NSRect(x: center.x - Self.radius, y: center.y - Self.radius,
                                                width: 2 * Self.radius, height: 2 * Self.radius)).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
