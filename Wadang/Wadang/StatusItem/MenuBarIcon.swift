import AppKit

/// The menu bar item's picture: the quota, the time and the battery side by side, whichever of them
/// are shown. The quota and the battery are one half-round scale of 11 ticks. Drawn as a template
/// image, so it turns white or black with the menu bar, unless something wants a look first: that
/// part is then in the accent.
nonisolated struct MenuBarIcon: Equatable, Sendable {
    /// One tick: how strong its ink is, and whether in the accent.
    struct Tick: Equatable, Sendable {
        static let lit = Tick(opacity: 1), changing = Tick(opacity: 0.55), unlit = Tick(opacity: 0.26), absent = Tick(opacity: 0.14)
        var opacity: CGFloat
        var accent = false
    }

    static let tickCount = 11

    /// The charge scale: lit to the charge, the tick the next half hour changes at half; a needle
    /// at the charge, or on external power a plug in its place.
    struct Battery: Equatable, Sendable {
        enum Mark: Equatable, Sendable {
            /// The needle, at a share of the scale.
            case needle(Double)
            case plug
        }

        let ticks: [Tick]
        let mark: Mark
        let markAccent: Bool

        init(status: BatteryStatus) {
            let low = status.isLow
            ticks = ChargeTicks.looks(status, count: MenuBarIcon.tickCount).map { look in
                switch look {
                case .lit: Tick(opacity: Tick.lit.opacity, accent: low)
                case .changing: Tick(opacity: Tick.changing.opacity, accent: low)
                case .unlit: .unlit
                }
            }
            mark = status.connected ? .plug : .needle(status.level)
            markAccent = low || status.isUndersupplied
        }
    }

    /// The quota scale in a run of ticks per provider, one tick's place between runs: each lit for
    /// what is left of its tightest window, round a sparkle. One with nothing to show is faintest.
    struct Quota: Equatable, Sendable {
        /// Nil is an empty place between runs.
        let ticks: [Tick?]

        init(segments: [QuotaBoard.Segment], now: Date) {
            let count = max(1, segments.count), run = (MenuBarIcon.tickCount - (count - 1)) / count
            var ticks: [Tick?] = []
            for (i, segment) in segments.enumerated() {
                if i > 0 { ticks.append(nil) }
                guard let window = segment.window?.current(at: now) else {
                    ticks += Array(repeating: .absent, count: run)
                    continue
                }
                let attention = !segment.stale && window.needsAttention(at: now)
                if window.isEmpty {
                    ticks += Array(repeating: attention ? Tick(opacity: 0.55, accent: true) : .unlit, count: run)
                    continue
                }
                let lit = min(run, Int((window.remaining * Double(run) - 1e-9).rounded(.up)))
                ticks += (0..<run).map { $0 < lit ? Tick(opacity: 1, accent: attention) : .unlit }
            }
            self.ticks = ticks
        }
    }

    var quota: Quota?
    var time: String?
    var battery: Battery?

    var usesAccent: Bool {
        battery.map { $0.markAccent || $0.ticks.contains(where: \.accent) } == true
            || quota.map { $0.ticks.contains { $0?.accent == true } } == true
    }

    // MARK: drawing, in points from the top left

    static let height: CGFloat = 22
    static let spacing: CGFloat = 6
    static var font: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }
    /// The scale's outer radius, so half its width.
    private static let outer: CGFloat = 8.95, inner: CGFloat = 6.2
    private static let middle = height / 2, pivot = middle + 3.7

    private var timeWidth: CGFloat { time.map { ($0 as NSString).size(withAttributes: [.font: Self.font]).width } ?? 0 }

    var size: NSSize {
        let widths = [quota.map { _ in 2 * Self.outer }, time.map { _ in timeWidth }, battery.map { _ in 2 * Self.outer }].compactMap { $0 }
        return NSSize(width: widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * Self.spacing, height: Self.height)
    }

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
        var x: CGFloat = 0
        if let quota {
            let center = CGPoint(x: x + Self.outer, y: Self.pivot)
            drawTicks(quota.ticks, center, ink)
            drawSymbol("sparkle", at: CGPoint(x: center.x, y: center.y - 2.2), height: 6.7, ink)
            x += 2 * Self.outer + Self.spacing
        }
        if let time {
            // On a half point, where the digits' feet are sharp; their caps are centred to a quarter.
            let baseline = ((Self.middle + Self.font.capHeight / 2) * 2).rounded() / 2
            (time as NSString).draw(at: NSPoint(x: x, y: baseline - Self.font.ascender), withAttributes: [.font: Self.font, .foregroundColor: ink])
            x += timeWidth + Self.spacing
        }
        if let battery {
            let center = CGPoint(x: x + Self.outer, y: Self.pivot)
            drawTicks(battery.ticks, center, ink)
            let color = battery.markAccent ? Self.accent : ink
            switch battery.mark {
            case .plug: drawSymbol("powerplug.portrait.fill", at: CGPoint(x: center.x, y: center.y - 2), height: 6.9, color)
            case .needle(let share):
                let needle = NSBezierPath()
                needle.move(to: center)
                needle.line(to: Self.point(center, -100 + 200 * share, 4.9))
                needle.lineWidth = 1.7
                needle.lineCapStyle = .round
                color.set()
                needle.stroke()
                NSBezierPath(ovalIn: NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)).fill()
            }
        }
    }

    private static func point(_ center: CGPoint, _ degrees: Double, _ radius: CGFloat) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(sin(a)), y: center.y - radius * CGFloat(cos(a)))
    }

    /// The ticks from lower left over the top to lower right, 20° apart.
    private func drawTicks(_ ticks: [Tick?], _ center: CGPoint, _ ink: NSColor) {
        for (i, tick) in ticks.enumerated() {
            guard let tick else { continue }
            let degrees = -100 + 20 * Double(i), line = NSBezierPath()
            line.move(to: Self.point(center, degrees, Self.inner))
            line.line(to: Self.point(center, degrees, Self.outer))
            line.lineWidth = 1.4
            Self.faded(tick.accent ? Self.accent : ink, tick.opacity).set()
            line.stroke()
        }
    }

    /// `color` at a share of its own strength: `labelColor` is already a little see-through.
    private static func faded(_ color: NSColor, _ opacity: CGFloat) -> NSColor {
        guard opacity < 1, let plain = color.usingColorSpace(.sRGB) else { return color }
        return plain.withAlphaComponent(plain.alphaComponent * opacity)
    }

    /// An SF Symbol centred at `at`, `height` tall with the margin it comes with (about an eighth).
    private func drawSymbol(_ name: String, at: CGPoint, height: CGFloat, _ color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 40, weight: .semibold)) else { return }
        let width = height * symbol.size.width / symbol.size.height
        let rect = NSRect(x: at.x - width / 2, y: at.y - height / 2, width: width, height: height)
        let tinted = NSImage(size: symbol.size, flipped: false) { r in
            symbol.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
