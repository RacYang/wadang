import AppKit

/// The menu bar battery glyph: a capsule with no outline, in the same light and dark as the quota
/// ring. Points, top-left origin.
nonisolated struct BatteryIcon: Equatable, Sendable {
    enum Mark: Equatable, Sendable { case none, arrowIn, arrowOut, plug }

    /// Tight round the body and the terminal, so the menu bar centres the whole battery in its
    /// highlight; spare width on one side shows up as an off-centre icon.
    static let size = NSSize(width: 26.2, height: 14)
    /// The capsule; the charge fills it from the left.
    static let body = CGRect(x: 0, y: 1.5, width: 23, height: 11)
    static let bodyRadius: CGFloat = 3.6
    static let terminal = CGRect(x: 24.3, y: 4.8, width: 1.9, height: 4.4)
    /// Minimum visible forecast segment so any real flow shows up.
    static let minimumSegment: CGFloat = 1.5
    /// Forecast lengths are rounded to this step so tiny power changes do not redraw the icon.
    static let step: CGFloat = 0.5
    static let empty: CGFloat = 0.26

    /// Solid fill width.
    var solidWidth: CGFloat
    /// Translucent segment after the solid fill (charging), width.
    var gainWidth: CGFloat
    /// Translucent segment at the end of the charge, cut off from it (draining), width.
    var lossWidth: CGFloat
    var mark: Mark
    var lowPowerMode: Bool
    /// The terminal lights up once the battery is full.
    var full: Bool

    init(status: BatteryStatus) {
        let inner = Self.body.width
        let level = CGFloat(status.level)
        let delta = CGFloat(status.forecast) * inner
        let levelWidth = Self.quantize(level * inner)

        if delta > 0 {
            solidWidth = levelWidth
            gainWidth = min(inner - levelWidth, max(Self.minimumSegment, Self.quantize(delta)))
            lossWidth = 0
        } else if delta < 0 {
            let loss = min(levelWidth, max(Self.minimumSegment, Self.quantize(-delta)))
            solidWidth = levelWidth - loss
            gainWidth = 0
            lossWidth = loss
        } else {
            solidWidth = levelWidth
            gainWidth = 0
            lossWidth = 0
        }

        switch status.flow {
        case .charging: mark = .arrowIn
        case .pluggedDraining: mark = .arrowOut
        case .pluggedIdle: mark = .plug
        case .onBattery: mark = .none
        }
        lowPowerMode = status.lowPowerMode
        full = status.percent >= 100
    }

    private static func quantize(_ value: CGFloat) -> CGFloat {
        (value / step).rounded() * step
    }

    /// Template image unless Low Power Mode is on, where the fill is yellow like the native icon.
    func image() -> NSImage {
        let icon = self
        let image = NSImage(size: Self.size, flipped: true) { _ in
            icon.draw()
            return true
        }
        image.isTemplate = !lowPowerMode
        return image
    }

    private func draw() {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let ink: NSColor = lowPowerMode ? .labelColor : .black
        let fill: NSColor = lowPowerMode ? .systemYellow : .black
        let body = Self.body

        // The terminal, lit once full.
        ink.withAlphaComponent(full ? 1 : Self.empty).setFill()
        NSBezierPath(roundedRect: Self.terminal, xRadius: 0.95, yRadius: 0.95).fill()

        // Everything inside the capsule's shape: the empty part, the forecast, the charge.
        ctx.saveGState()
        NSBezierPath(roundedRect: body, xRadius: Self.bodyRadius, yRadius: Self.bodyRadius).addClip()
        func band(_ from: CGFloat, _ width: CGFloat, _ color: NSColor) {
            guard width > 0 else { return }
            color.setFill()
            NSRect(x: body.minX + from, y: body.minY, width: width, height: body.height).fill()
        }
        let charge = solidWidth + gainWidth + lossWidth
        band(charge, body.width - charge, ink.withAlphaComponent(Self.empty))
        band(solidWidth, gainWidth + lossWidth, fill.withAlphaComponent(0.55))
        band(0, solidWidth, fill)
        // The part of the charge about to go is cut off from the rest by a thin gap, so it does not
        // read as a gain.
        if lossWidth > 0, solidWidth > 0 {
            knockOut(ctx) { NSRect(x: body.minX + solidWidth, y: body.minY, width: 0.8, height: body.height).fill() }
        }
        ctx.restoreGState()

        // Center mark with a knocked-out halo so it reads on top of the fill.
        switch mark {
        case .none:
            break
        case .arrowIn, .arrowOut:
            let points = Self.chevron(mark)
            let path = NSBezierPath()
            path.move(to: points[0])
            path.line(to: points[1])
            path.line(to: points[2])
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            knockOut(ctx) {
                path.lineWidth = 3.6
                path.stroke()
            }
            ink.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        case .plug:
            drawSymbol("powerplug.portrait.fill", center: CGPoint(x: body.midX, y: body.midY), height: 9.4, ink: ink, ctx: ctx)
        }
    }

    /// Chevron stroke points, symmetric about the centre of the body so the arrow sits in the
    /// middle of the battery for both directions (a hand-tuned offset once pushed it off-centre).
    static func chevron(_ mark: Mark) -> [CGPoint] {
        let c = CGPoint(x: body.midX, y: body.midY)
        let halfWidth: CGFloat = 1.45, halfHeight: CGFloat = 3.1
        let tip: CGFloat = mark == .arrowOut ? -halfWidth : halfWidth
        return [CGPoint(x: c.x - tip, y: c.y - halfHeight),
                CGPoint(x: c.x + tip, y: c.y),
                CGPoint(x: c.x - tip, y: c.y + halfHeight)]
    }

    /// Draws an SF Symbol centered at `center`, with a knocked-out halo around it.
    private func drawSymbol(_ name: String, center: CGPoint, height: CGFloat, ink: NSColor, ctx: CGContext) {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: height, weight: .semibold)) else { return }
        let scale = height / base.size.height
        let size = NSSize(width: base.size.width * scale, height: height)
        let rect = NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        let tinted = NSImage(size: size, flipped: false) { r in
            base.draw(in: r)
            ink.set()
            r.fill(using: .sourceAtop)
            return true
        }
        let halo: CGFloat = 1.1
        for dx in [-halo, 0, halo] {
            for dy in [-halo, 0, halo] where dx != 0 || dy != 0 {
                tinted.draw(in: rect.offsetBy(dx: dx, dy: dy), from: .zero, operation: .destinationOut, fraction: 1,
                            respectFlipped: true, hints: nil)
            }
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// Clears whatever the closure strokes or fills.
    private func knockOut(_ ctx: CGContext, _ body: () -> Void) {
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        NSColor.black.setStroke()
        NSColor.black.setFill()
        body()
        ctx.restoreGState()
    }
}
