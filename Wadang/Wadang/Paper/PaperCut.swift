import AppKit

/// How high a piece of paper lies, told by its shadow. The light comes from the top left.
nonisolated enum PaperShadow: Sendable {
    /// Printed, or so flat that it has none.
    case none
    /// A small piece, stuck down.
    case cut
    /// One sheet on another.
    case lie
    /// An edge that stands up a little.
    case lift
    /// Hung clear of what is behind it.
    case hang

    struct Layer: Sendable {
        let x, y, blur, alpha: CGFloat
    }

    var layers: [Layer] {
        switch self {
        case .none: []
        case .cut: [Layer(x: 0.15, y: 0.4, blur: 0.6, alpha: 0.30)]
        case .lie: [Layer(x: 0.2, y: 0.5, blur: 0.7, alpha: 0.30), Layer(x: 0.6, y: 1.5, blur: 2.2, alpha: 0.18)]
        case .lift: [Layer(x: 0.2, y: 0.5, blur: 0.7, alpha: 0.28), Layer(x: 0.8, y: 2, blur: 3.2, alpha: 0.20), Layer(x: 1.8, y: 4.6, blur: 8, alpha: 0.12)]
        case .hang: [Layer(x: 0.3, y: 0.8, blur: 1.2, alpha: 0.22), Layer(x: 1.6, y: 4.5, blur: 8, alpha: 0.20), Layer(x: 3, y: 10, blur: 20, alpha: 0.14)]
        }
    }

    static func strength(_ theme: PaperTheme) -> CGFloat { theme.isDark ? 1.7 : 1 }
}

/// One piece of paper, or of print.
nonisolated struct PaperCut: Equatable, @unchecked Sendable {
    var path: CGPath
    var color: PaperColor
    var shadow = PaperShadow.none
    /// How bright the cut edge towards the light is; only for paper, which has a shadow.
    var light: CGFloat = 0.5
    var opacity: CGFloat = 1

    /// How much white is on the lit edge.
    static func edge(_ light: CGFloat, _ theme: PaperTheme) -> CGFloat { light * (theme.isDark ? 0.35 : 0.8) }
    /// Where the lit edge ends, from the paper's own.
    static let edgeOffset = CGVector(dx: 0.25, dy: 0.45)
}

/// Draws cuts into a picture.
nonisolated enum PaperPainter {
    /// A picture of `rect`, in points with y down, at `scale` pixels to the point.
    static func image(_ rect: CGRect, scale: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        body(ctx)
        return ctx.makeImage()
    }

    static func draw(_ cuts: [PaperCut], in ctx: CGContext, theme: PaperTheme) { cuts.forEach { draw($0, in: ctx, theme: theme) } }

    static func draw(_ cut: PaperCut, in ctx: CGContext, theme: PaperTheme) {
        guard !cut.path.isEmpty else { return }
        drawShadow(cut, in: ctx, theme: theme)
        ctx.addPath(cut.path)
        ctx.setFillColor(cut.color.cg(alpha: cut.opacity))
        ctx.fillPath()
        guard !cut.shadow.layers.isEmpty, cut.light > 0 else { return }
        ctx.saveGState()
        ctx.addPath(cut.path)
        ctx.clip()
        ctx.translateBy(x: PaperCut.edgeOffset.dx, y: PaperCut.edgeOffset.dy)
        ctx.addRect(cut.path.boundingBox.insetBy(dx: -9, dy: -9))
        ctx.addPath(cut.path)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: PaperCut.edge(cut.light, theme) * cut.opacity))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
    }

    /// Only round the paper, not under it.
    static func drawShadow(_ cut: PaperCut, in ctx: CGContext, theme: PaperTheme, under: Bool = false) {
        // Shadows are set in pixels with y up, whatever the context is turned or scaled to.
        let scale = abs(ctx.ctm.a), away = ctx.boundingBoxOfClipPath.width + cut.path.boundingBox.width + 100
        for layer in cut.shadow.layers {
            ctx.saveGState()
            if !under {
                ctx.addRect(ctx.boundingBoxOfClipPath.union(cut.path.boundingBox).insetBy(dx: -9, dy: -9))
                ctx.addPath(cut.path)
                ctx.clip(using: .evenOdd)
            }
            // The paper itself is drawn out of the picture and only its shadow falls in it.
            ctx.setShadow(offset: CGSize(width: (layer.x + away) * scale, height: -layer.y * scale), blur: layer.blur * scale,
                          color: theme.shade.cg(alpha: min(1, layer.alpha * PaperShadow.strength(theme) * cut.opacity)))
            ctx.translateBy(x: -away, y: 0)
            ctx.addPath(cut.path)
            ctx.setFillColor(theme.shade.cg)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// The grain of the paper over everything drawn so far, kept to `path`. Two pixels to the point,
    /// always from the panel's own corner, so neighbouring sheets look cut from one.
    static func drawGrain(over path: CGPath, in ctx: CGContext, theme: PaperTheme) {
        guard let grain = PaperGrain.image(theme) else { return }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .high
        let size = CGSize(width: grain.width / 2, height: grain.height / 2)
        // Pictures are drawn upside down where y goes down.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(grain, in: CGRect(origin: .zero, size: size))
        ctx.restoreGState()
    }
}

/// The paper's own unevenness: dark and light specks and fibres, see-through. A little larger than
/// the largest panel.
nonisolated enum PaperGrain {
    static func image(_ theme: PaperTheme) -> CGImage? { theme.isDark ? dark : light }

    private static let light = CGImage.asset("PaperLight"), dark = CGImage.asset("PaperDark")
}

nonisolated extension CGImage {
    static func asset(_ name: String) -> CGImage? { NSImage(named: name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
