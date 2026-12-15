import AppKit

/// The menu bar item's picture: what is shown, side by side in the panel's order, each a small tile
/// end, and the time between them as text. A tile end is a rim, a ring of rays lit from the bottom up
/// both sides at once, and in the middle the sign of what it stands for. Drawn as a template image,
/// so it turns white or black with the menu bar, unless something wants a look first: that part is
/// then in the accent.
nonisolated struct MenuBarIcon: Equatable, Sendable {
    enum Part: Equatable, Sendable {
        case tile(Tile)
        case time(String)
    }

    struct Tile: Equatable, Sendable {
        enum Sign: Equatable, Sendable { case sparkle, wifi, noNetwork, cable, pulse, plug, battery }
        enum Ray: Equatable, Sendable {
            case lit
            /// Will be gone, or filled, in half an hour.
            case changing
            case unlit
        }

        /// From the bottom ray to the top one, along either side.
        static let steps = 12

        let sign: Sign
        /// One per step, `steps + 1` in all.
        var rays = Array(repeating: Ray.unlit, count: steps + 1)
        var raysAccent = false
        var signAccent = false
        /// Nothing to show: the sign is faint too.
        var isFaint = false

        /// Rays lit to `level`, 0 to 1, the bottom one always.
        static func rays(_ level: Double) -> [Ray] {
            let top = Int((min(1, max(0, level)) * Double(steps)).rounded())
            return (0...steps).map { $0 <= top ? .lit : .unlit }
        }

        /// The tightest of the providers shown: its rays in the accent when it goes faster than time,
        /// the sparkle when it is used up.
        static func quota(_ segments: [QuotaBoard.Segment], now: Date) -> Tile {
            guard let segment = QuotaBoard.tightest(segments, at: now), let window = segment.window?.current(at: now) else {
                return Tile(sign: .sparkle, isFaint: true)
            }
            let attention = !segment.stale && window.needsAttention(at: now)
            return window.isEmpty ? Tile(sign: .sparkle, signAccent: attention)
                : Tile(sign: .sparkle, rays: rays(window.remaining), raysAccent: attention)
        }

        /// The speed down.
        static func network(_ status: NetStatus?) -> Tile {
            switch status {
            case nil: Tile(sign: .wifi, isFaint: true)
            case .offline: Tile(sign: .noNetwork, signAccent: true)
            case .online(let link, let down, _): Tile(sign: link.kind == .wired ? .cable : .wifi, rays: rays(down.share))
            }
        }

        /// The CPU or the memory, whichever is tighter.
        static func load(_ status: LoadStatus?) -> Tile {
            guard let status else { return Tile(sign: .pulse, isFaint: true) }
            return Tile(sign: .pulse, rays: rays(Double(status.percent(status.tighter)) / 100), raysAccent: status.needsAttention(status.tighter))
        }

        static func battery(_ status: BatteryStatus) -> Tile {
            let rays = ChargeTicks.looks(status, count: steps + 1, rounded: true).map { look -> Ray in
                switch look {
                case .lit: .lit
                case .changing: .changing
                case .unlit: .unlit
                }
            }
            return Tile(sign: status.connected ? .plug : .battery, rays: rays, raysAccent: status.isLow, signAccent: status.isLow || status.isUndersupplied)
        }
    }

    var parts: [Part]

    var usesAccent: Bool {
        parts.contains { if case .tile(let tile) = $0 { tile.raysAccent || tile.signAccent } else { false } }
    }

    // MARK: drawing, in points from the top left

    static let height: CGFloat = 22
    static var font: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }
    private static let middle = height / 2
    /// The rim's middle and its width.
    private static let rim: CGFloat = 7.55, rimWidth: CGFloat = 0.8
    private static let tileWidth = 2 * rim + rimWidth
    /// Between two tiles, and between a tile and the time.
    private static let gap: CGFloat = 2.6, timeGap: CGFloat = 4.2

    /// Each part with its left end and its width.
    private var layout: [(part: Part, x: CGFloat, width: CGFloat)] {
        var result: [(part: Part, x: CGFloat, width: CGFloat)] = [], end: CGFloat = 0, lastIsTime = false
        for part in parts {
            let isTime: Bool, width: CGFloat
            switch part {
            case .time(let time): (isTime, width) = (true, (time as NSString).size(withAttributes: [.font: Self.font]).width)
            case .tile: (isTime, width) = (false, Self.tileWidth)
            }
            let x = result.isEmpty ? 0 : end + (isTime || lastIsTime ? Self.timeGap : Self.gap)
            result.append((part, x, width))
            (end, lastIsTime) = (x + width, isTime)
        }
        return result
    }

    var size: NSSize { NSSize(width: layout.last.map { $0.x + $0.width } ?? 0, height: Self.height) }

    func image() -> NSImage {
        let icon = self
        let image = NSImage(size: size, flipped: true) { _ in
            icon.draw()
            return true
        }
        image.isTemplate = !usesAccent
        return image
    }

    private static let accent = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 138 / 255, blue: 61 / 255, alpha: 1)
            : NSColor(srgbRed: 232 / 255, green: 89 / 255, blue: 12 / 255, alpha: 1)
    }

    private func draw() {
        let ink: NSColor = usesAccent ? .labelColor : .black
        for (part, x, width) in layout {
            switch part {
            case .time(let time):
                // On a half point, where the digits' feet are sharp; their caps are centred to a quarter.
                let baseline = ((Self.middle + Self.font.capHeight / 2) * 2).rounded() / 2
                (time as NSString).draw(at: NSPoint(x: x, y: baseline - Self.font.ascender), withAttributes: [.font: Self.font, .foregroundColor: ink])
            case .tile(let tile): Self.draw(tile, at: CGPoint(x: x + width / 2, y: Self.middle), ink)
            }
        }
    }

    private static func draw(_ tile: Tile, at c: CGPoint, _ ink: NSColor) {
        ink.set()
        let edge = NSBezierPath(ovalIn: NSRect(x: c.x - rim, y: c.y - rim, width: 2 * rim, height: 2 * rim))
        edge.lineWidth = rimWidth
        edge.stroke()

        let lit = NSBezierPath(), changing = NSBezierPath(), unlit = NSBezierPath()
        for (step, ray) in tile.rays.enumerated() {
            for side in step == 0 || step == Tile.steps ? [1.0] : [1, -1] {
                let degrees = side * (180 - 180 * Double(step) / Double(Tile.steps))
                switch ray {
                case .lit: addRay(lit, c, degrees, to: 3.9, width: 1.15, tip: 0.42)
                case .changing: addRay(changing, c, degrees, to: 3.9, width: 1.15, tip: 0.42)
                case .unlit: addRay(unlit, c, degrees, to: 5.5, width: 0.8, tip: 0.7)
                }
            }
        }
        let rayColor = tile.raysAccent ? accent : ink
        for (path, color, opacity) in [(lit, rayColor, 1), (changing, rayColor, 0.5), (unlit, ink, 0.3)] as [(NSBezierPath, NSColor, CGFloat)] {
            faded(color, opacity).set()
            path.fill()
        }
        draw(tile.sign, at: c, faded(tile.signAccent ? accent : ink, tile.isFaint ? 0.35 : 1))
    }

    /// A ray from just inside the rim in to `to`, tapering from `width` to `tip`.
    private static func addRay(_ path: NSBezierPath, _ c: CGPoint, _ degrees: Double, to inner: CGFloat, width: CGFloat, tip: CGFloat) {
        let outer: CGFloat = 6.45, a = degrees * .pi / 180, out = CGVector(dx: sin(a), dy: -cos(a))
        func corner(_ r: CGFloat, _ off: CGFloat) -> NSPoint { NSPoint(x: c.x + r * out.dx - off * out.dy, y: c.y + r * out.dy + off * out.dx) }
        path.move(to: corner(outer, -width / 2))
        for p in [corner(outer, width / 2), corner(inner, tip / 2), corner(inner, -tip / 2)] { path.line(to: p) }
        path.close()
    }

    /// The sign in the middle, within 3.3 of it or so, solid or in a line about a point wide.
    private static func draw(_ sign: Tile.Sign, at c: CGPoint, _ color: NSColor) {
        color.set()
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            NSBezierPath(ovalIn: NSRect(x: c.x + x - r, y: c.y + y - r, width: 2 * r, height: 2 * r)).fill()
        }
        func line(_ points: [(CGFloat, CGFloat)]) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: c.x + points[0].0, y: c.y + points[0].1))
            for p in points.dropFirst() { path.line(to: NSPoint(x: c.x + p.0, y: c.y + p.1)) }
            stroke(path)
        }
        func stroke(_ path: NSBezierPath) {
            (path.lineWidth, path.lineCapStyle, path.lineJoinStyle) = (1.1, .round, .round)
            path.stroke()
        }
        func arcs() {
            dot(0, 2, 0.85)
            for r in [2.3, 4] {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: NSPoint(x: c.x, y: c.y + 2), radius: r, startAngle: -137, endAngle: -43)
                stroke(arc)
            }
        }
        switch sign {
        case .sparkle: drawSymbol("sparkle", at: c, height: 6.7, color)
        case .plug: drawSymbol("powerplug.portrait.fill", at: c, height: 5.8, color)
        case .battery:
            NSBezierPath(roundedRect: NSRect(x: c.x - 2.6, y: c.y - 1.4, width: 4.6, height: 2.8), xRadius: 0.8, yRadius: 0.8).fill()
            NSBezierPath(roundedRect: NSRect(x: c.x + 2.2, y: c.y - 0.65, width: 0.7, height: 1.3), xRadius: 0.3, yRadius: 0.3).fill()
        case .wifi: arcs()
        case .noNetwork:
            faded(color, 0.5).set()
            arcs()
            color.set()
            line([(-2.7, -2.6), (2.7, 2.8)])
        case .cable:
            // A line joining two ends, bent: straight it would read as a dumbbell.
            let path = NSBezierPath()
            path.move(to: NSPoint(x: c.x - 2.25, y: c.y + 1.7))
            path.curve(to: NSPoint(x: c.x + 2.25, y: c.y - 1.7), controlPoint1: NSPoint(x: c.x + 1.6, y: c.y + 1.7), controlPoint2: NSPoint(x: c.x - 1.6, y: c.y - 1.7))
            stroke(path)
            dot(-2.25, 1.7, 1.15)
            dot(2.25, -1.7, 1.15)
        case .pulse: line([(-3, 0.3), (-1.6, 0.3), (-0.8, -2.3), (0.5, 2.4), (1.3, 0.3), (3, 0.3)])
        }
    }

    /// `color` at a share of its own strength: `labelColor` is already a little see-through.
    private static func faded(_ color: NSColor, _ opacity: CGFloat) -> NSColor {
        guard opacity < 1, let plain = color.usingColorSpace(.sRGB) else { return color }
        return plain.withAlphaComponent(plain.alphaComponent * opacity)
    }

    /// An SF Symbol centred at `at`, `height` tall with the margin it comes with (about an eighth).
    private static func drawSymbol(_ name: String, at: CGPoint, height: CGFloat, _ color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 40, weight: .semibold)) else { return }
        let width = height * symbol.size.width / symbol.size.height
        let rect = NSRect(x: at.x - width / 2, y: at.y - height / 2, width: width, height: height)
        let tinted = NSImage(size: symbol.size, flipped: false) { r in
            symbol.draw(in: r)
            color.set()
            r.fill(using: .sourceIn)
            return true
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
