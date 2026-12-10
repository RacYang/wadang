import AppKit

/// The menu bar glyph: a bar per provider, filled from the bottom for what is left of its
/// tightest window and dim above. Before the first reading it is three dim bars.
nonisolated struct QuotaGlyph: Equatable {
    static let barWidth: CGFloat = 3
    static let gap: CGFloat = 2
    static let height: CGFloat = 14
    static let dim: CGFloat = 0.28

    /// Each bar's filled height in half points, so it redraws only when a bar changes on screen.
    let fills: [Int]

    init(remaining: [Double]) {
        fills = remaining.map(Self.fill)
    }

    /// Half points filled for a share left: none only when nothing is left, else at least the
    /// round foot of the bar.
    static func fill(_ remaining: Double) -> Int {
        guard remaining >= 0.005 else { return 0 }
        return Int((max(barWidth, height * min(1, remaining)) * 2).rounded())
    }

    private var bars: [Int] { fills.isEmpty ? [0, 0, 0] : fills }

    var size: NSSize {
        let n = CGFloat(bars.count)
        return NSSize(width: n * Self.barWidth + (n - 1) * Self.gap, height: Self.height)
    }

    func image() -> NSImage {
        let bars = bars
        let image = NSImage(size: size, flipped: false) { _ in
            for (i, fill) in bars.enumerated() {
                let track = NSRect(x: CGFloat(i) * (Self.barWidth + Self.gap), y: 0, width: Self.barWidth, height: Self.height)
                let shape = NSBezierPath(roundedRect: track, xRadius: Self.barWidth / 2, yRadius: Self.barWidth / 2)
                NSColor.black.withAlphaComponent(Self.dim).setFill()
                shape.fill()
                guard fill > 0 else { continue }
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                NSColor.black.setFill()
                NSRect(x: track.minX, y: 0, width: Self.barWidth, height: CGFloat(fill) / 2).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
