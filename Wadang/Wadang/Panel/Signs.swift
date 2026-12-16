import CoreGraphics

/// The small signs of the panel, cut from paper like the rest rather than taken from the system's.
/// Each sits round 0, 0. (A `CGPath` never changes, though it is not marked as safe to share.)
nonisolated enum Signs {
    /// 36 high.
    nonisolated(unsafe) static let bolt = PaperPath.svg("M5.5 -18 L-12 3.5 L-2.5 3.5 L-6 18 L12 -4 L2.5 -4 Z")
    /// 17 high.
    nonisolated(unsafe) static let plug = PaperPath.union([PaperPath.rect(-4.6, -3.5, 9.2, 8, r: 2.6), PaperPath.rect(-3.2, -8.4, 1.9, 6, r: 0.8),
                                       PaperPath.rect(1.3, -8.4, 1.9, 6, r: 0.8), PaperPath.rect(-0.95, 3, 1.9, 5.4)])
    /// A line with an end at either side.
    nonisolated(unsafe) static let wired = PaperPath.union([PaperPath.circle(-8.55, 0, 3.78), PaperPath.circle(8.55, 0, 3.78), PaperPath.rect(-8.55, -1.35, 17.1, 2.7)])
    /// An arch over either of the two above: through a VPN or a proxy.
    nonisolated(unsafe) static let arch = PaperPath.circle(0, 3, 19).intersection(PaperPath.rect(-30, -30, 60, 35)).subtracting(PaperPath.circle(0, 3, 16))

    /// Wi-Fi's foot and arcs, from the inside out.
    nonisolated(unsafe) static let wifi: [CGPath] = {
        let r: CGFloat = 8.6
        return [fan(r, from: 0, to: 0.5), fan(r, from: 0.81, to: 1.15), fan(r, from: 1.49, to: 1.83)]
    }()

    /// The whole fan with a cross cut in it.
    nonisolated(unsafe) static let offline: CGPath = {
        let r: CGFloat = 13
        let cross = PaperPath.rect(-0.58 * r, -0.15 * r, 1.16 * r, 0.3 * r, r: 0.1 * r).union(PaperPath.rect(-0.15 * r, -0.58 * r, 0.3 * r, 1.16 * r, r: 0.1 * r))
        let sheet = PaperPath.circle(0, r, 2 * r).intersection(PaperPath.polygon((0, r), (-2.6 * r, -1.35 * r), (2.6 * r, -1.35 * r)))
        return sheet.subtracting(cross.moved(0, -0.26 * r, degrees: 45))
    }()

    private static func fan(_ r: CGFloat, from: CGFloat, to: CGFloat) -> CGPath {
        let foot = 0.86 * r, wedge = PaperPath.polygon((0, foot), (-2.4 * r, foot - 2.4 * r), (2.4 * r, foot - 2.4 * r))
        let disc = PaperPath.circle(0, foot, to * r).intersection(wedge)
        return from > 0 ? disc.subtracting(PaperPath.circle(0, foot, from * r)) : disc
    }

    nonisolated(unsafe) static let sun = PaperPath.union([PaperPath.circle(0, 0, 3.6)] + (0..<8).map { PaperPath.rect(-0.75, -7.2, 1.5, 2.6, r: 0.7).moved(0, 0, degrees: 45 * CGFloat($0)) })
    nonisolated(unsafe) static let moon = PaperPath.circle(0, 0, 5.6).subtracting(PaperPath.circle(3.2, -1.6, 4.9))
    nonisolated(unsafe) static let glass: CGPath = {
        let handle = CGMutablePath()
        handle.addLines(between: [CGPoint(x: 3.4, y: 3.5), CGPoint(x: 6.6, y: 6.7)])
        return PaperPath.circle(0, 0, 4.8).subtracting(PaperPath.circle(0, 0, 3.2)).union(PaperPath.stroke(handle, 1.8))
    }()

    /// Leads on.
    static func more(_ x: CGFloat, _ y: CGFloat, scale s: CGFloat) -> CGPath {
        chevron([CGPoint(x: x, y: y - 4.2 * s), CGPoint(x: x + 4.2 * s, y: y), CGPoint(x: x, y: y + 4.2 * s)], s)
    }

    /// Leads back.
    static func back(_ x: CGFloat, _ y: CGFloat, scale s: CGFloat = 1.15) -> CGPath {
        chevron([CGPoint(x: x + 4.6 * s, y: y - 5 * s), CGPoint(x: x, y: y), CGPoint(x: x + 4.6 * s, y: y + 5 * s)], s)
    }

    private static func chevron(_ points: [CGPoint], _ s: CGFloat) -> CGPath {
        let line = CGMutablePath()
        line.addLines(between: points)
        return PaperPath.stroke(line, 2 * s)
    }
}
