import AppKit

/// Geometry of the menu bar battery glyph, in points, top-left origin.
nonisolated struct BatteryIcon: Equatable, Sendable {
    enum Mark: Equatable, Sendable { case none, arrowIn, arrowOut, plug }

    /// Tight around the drawing (body stroke from x 0.1, nub to x 28.6) so the menu bar centres the
    /// whole battery in its highlight; spare width on one side shows up as an off-centre icon.
    static let size = NSSize(width: 28.7, height: 14)
    static let innerRect = CGRect(x: 2.2, y: 2.2, width: 21, height: 9.6)
    /// Minimum visible forecast segment so any real flow shows up.
    static let minimumSegment: CGFloat = 1.5
    /// Forecast lengths are rounded to this step so tiny power changes do not redraw the icon.
    static let step: CGFloat = 0.5

    /// Solid fill width.
    var solidWidth: CGFloat
    /// Translucent segment after the solid fill (charging), width.
    var gainWidth: CGFloat
    /// Outlined segment at the end of the charge (draining), width.
    var lossWidth: CGFloat
    var mark: Mark
    var lowPowerMode: Bool

    init(status: BatteryStatus) {
        let inner = Self.innerRect.width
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
        let inner = Self.innerRect

        func rounded(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        }

        // Body outline and terminal.
        ink.withAlphaComponent(0.5).setStroke()
        let body = rounded(CGRect(x: 0.7, y: 0.7, width: 24, height: 12.6), 3.6)
        body.lineWidth = 1.2
        body.stroke()
        ink.withAlphaComponent(0.5).setFill()
        rounded(CGRect(x: 26.4, y: 4.6, width: 2.2, height: 4.8), 1).fill()

        // Empty track.
        ink.withAlphaComponent(0.22).setFill()
        rounded(inner, 2.2).fill()

        // Gain segment then solid fill on top.
        if gainWidth > 0 {
            fill.withAlphaComponent(0.55).setFill()
            rounded(CGRect(x: inner.minX, y: inner.minY, width: solidWidth + gainWidth, height: inner.height), 2.2).fill()
        }
        if solidWidth > 0 {
            fill.setFill()
            rounded(CGRect(x: inner.minX, y: inner.minY, width: max(solidWidth, Self.minimumSegment), height: inner.height), 2.2).fill()
        }

        // Loss segment: the part of the charge about to go, dimmed and split off from the solid
        // fill by a thin cut so it does not read as a gain.
        if lossWidth > 0 {
            fill.withAlphaComponent(0.55).setFill()
            rounded(CGRect(x: inner.minX, y: inner.minY, width: solidWidth + lossWidth, height: inner.height), 2.2).fill()
            if solidWidth > 0 {
                fill.setFill()
                rounded(CGRect(x: inner.minX, y: inner.minY, width: max(solidWidth, Self.minimumSegment), height: inner.height), 2.2).fill()
                knockOut(ctx) {
                    NSRect(x: inner.minX + solidWidth, y: inner.minY, width: 0.8, height: inner.height).fill()
                }
            }
        }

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
            drawSymbol("powerplug.portrait.fill", center: CGPoint(x: inner.midX, y: inner.midY), height: 9.4, ink: ink, ctx: ctx)
        }
    }

    /// Chevron stroke points, symmetric about the centre of the inner track so the arrow sits in the
    /// middle of the battery for both directions (a hand-tuned offset once pushed it off-centre).
    static func chevron(_ mark: Mark) -> [CGPoint] {
        let c = CGPoint(x: innerRect.midX, y: innerRect.midY)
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
