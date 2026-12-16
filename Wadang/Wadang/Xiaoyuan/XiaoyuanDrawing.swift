import AppKit

/// How the little one looks. The disc is a picture, never recoloured; its ring and its eyes are
/// drawn on it. All proportions are of its size and stay as they are.
nonisolated enum XiaoyuanLook {
    static let ink = PaperColor(0x3A342E)
    static let disc = CGImage.asset("XiaoyuanDisc")
    /// The picture's side, the ring at 1.
    static let discSide: CGFloat = 340 / 332
    static let eyes: [CGFloat] = [-11.4 / 74.8, 11.2 / 74.8]
    static let eyeHeight: CGFloat = -5.8 / 74.8
    static let eye = CGSize(width: 7.2 / 74.8, height: 8.4 / 74.8)
    /// Shut from here down.
    static let shut: CGFloat = 0.12

    /// The ring is thicker for its size the smaller it is, and grows inwards.
    static func ring(_ size: CGFloat) -> CGFloat { 1.3 + 0.5 * (size - Stage.small) / (Stage.large - Stage.small) }
    static func lid(_ size: CGFloat) -> CGFloat { max(size / 42, 0.7) }
    /// A shut eye's line, its middle at 0, 0.
    static func lidPath(_ size: CGFloat) -> CGPath {
        let path = CGMutablePath(), w = 0.144 * size
        path.move(to: CGPoint(x: -w / 2, y: 0))
        path.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: 0, y: size / 15))
        return path
    }

    /// The marks and the bolt.
    static func hot(isDark: Bool) -> PaperColor { PaperColor(isDark ? 0xFF7444 : 0xAE2B06) }
    static func plain(isDark: Bool) -> PaperColor { PaperColor(isDark ? 0xFFFFFF : 0x1C1714) }
    /// The panel's bolt, 11.5 high.
    nonisolated(unsafe) static let bolt: CGPath = {
        var small = CGAffineTransform(scaleX: 11.5 / 36, y: 11.5 / 36)
        return Signs.bolt.copy(using: &small) ?? Signs.bolt
    }()

    // MARK: a picture

    /// Draws a frame standing still, y down.
    static func draw(_ frame: Stage.Frame, isShortOfPower: Bool, isDark: Bool, in ctx: CGContext) {
        if let bolt = frame.bolt {
            ctx.addPath(Self.bolt.moved(bolt.x, bolt.y))
            ctx.setFillColor(plain(isDark: isDark).cg(alpha: frame.boltOpacity))
            ctx.fillPath()
        }
        for mark in frame.marks {
            ctx.saveGState()
            ctx.translateBy(x: mark.x, y: mark.y)
            ctx.scaleBy(x: mark.scale, y: mark.scale)
            ctx.addPath(Mark.of(mark.block, isOnPower: isShortOfPower).path)
            ctx.setFillColor(hot(isDark: isDark).cg(alpha: mark.opacity))
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
        draw(frame.face, in: ctx)
    }

    static func draw(_ face: Stage.Face, in ctx: CGContext) {
        let size = face.size, ring = ring(size), side = size * discSide
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: face.x, y: face.y)
        ctx.setAlpha(face.opacity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        if let disc {
            ctx.saveGState()
            ctx.interpolationQuality = .high
            // Pictures are drawn upside down where y goes down.
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(disc, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
            ctx.restoreGState()
        }
        ctx.setStrokeColor(ink.cg)
        ctx.setFillColor(ink.cg)
        ctx.setLineWidth(ring)
        ctx.strokeEllipse(in: CGRect(x: -size / 2, y: -size / 2, width: size, height: size).insetBy(dx: ring / 2, dy: ring / 2))
        // One pixel to the point: the eyes stand on whole ones.
        let isCoarse = abs(ctx.userSpaceToDeviceSpaceTransform.a) < 1.5
        for eye in eyes {
            var x = (eye + face.lookX) * size, y = (eyeHeight + face.lookY) * size
            if isCoarse { (x, y) = (x.rounded(), y.rounded()) }
            if face.eyes > shut {
                let w = Self.eye.width * size, h = Self.eye.height * size * face.eyes
                ctx.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
            } else {
                ctx.addPath(lidPath(size).moved(x, y))
                ctx.setLineWidth(lid(size))
                ctx.setLineCap(.round)
                ctx.strokePath()
            }
        }
    }
}

/// The little one and its marks as layers that play a run of frames worked out beforehand: the
/// system moves them, the app draws nothing meanwhile. In the stage's own coordinates.
@MainActor
final class XiaoyuanLayers {
    /// The place it is shown in: the menu bar, or the window over everything.
    enum Home { case bar, outside }

    let root = CALayer()
    private let home: Home
    private let face = CALayer(), disc = CALayer(), ring = CALayer(), eyes = CALayer(), open = CALayer(), lids = CALayer()
    private let openEyes = [CAShapeLayer(), CAShapeLayer()], lidLines = [CAShapeLayer(), CAShapeLayer()]
    private let marksLayer = CALayer(), bolt = CAShapeLayer(), curtain = CALayer()
    private let marks: [Block: CAShapeLayer] = Dictionary(uniqueKeysWithValues: Stage.order.map { ($0, CAShapeLayer()) })

    /// It is built at its largest and scaled down.
    private static let size = Stage.large

    init(_ home: Home) {
        self.home = home
        let size = Self.size, side = size * XiaoyuanLook.discSide, ink = XiaoyuanLook.ink.cg
        root.anchorPoint = .zero
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.contents = XiaoyuanLook.disc
        disc.minificationFilter = .trilinear
        ring.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        ring.cornerRadius = size / 2
        ring.borderColor = ink
        eyes.position = CGPoint(x: 0, y: XiaoyuanLook.eyeHeight * size)
        for (i, x) in XiaoyuanLook.eyes.enumerated() {
            let w = XiaoyuanLook.eye.width * size, h = XiaoyuanLook.eye.height * size
            openEyes[i].path = CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: nil)
            openEyes[i].fillColor = ink
            lidLines[i].path = XiaoyuanLook.lidPath(size)
            (lidLines[i].fillColor, lidLines[i].strokeColor, lidLines[i].lineCap) = (nil, ink, .round)
            for layer in [openEyes[i], lidLines[i]] { layer.position.x = x * size }
            open.addSublayer(openEyes[i])
            lids.addSublayer(lidLines[i])
        }
        [open, lids].forEach(eyes.addSublayer)
        [disc, ring, eyes].forEach(face.addSublayer)
        // What fades is one thing, not a disc with eyes showing through.
        face.allowsGroupOpacity = true
        marks.values.forEach {
            $0.fillRule = .evenOdd
            marksLayer.addSublayer($0)
        }
        bolt.path = XiaoyuanLook.bolt
        curtain.anchorPoint = .zero
        curtain.masksToBounds = home == .outside
        curtain.addSublayer(face)
        if home == .bar { [bolt, marksLayer, curtain].forEach(root.addSublayer) } else { [curtain, marksLayer].forEach(root.addSublayer) }
    }

    /// Puts the stage's point `origin` at the layers' own corner, at `corner` of the one above.
    func place(origin: CGPoint, at corner: CGPoint) {
        (root.bounds, root.position) = (CGRect(origin: origin, size: .zero), corner)
    }

    /// Plays `frames` from now and stays as in the last. Nothing of it shows below `ledge`.
    func play(_ frames: [Stage.Frame], ledge: CGFloat, isShortOfPower: Bool, isDark: Bool, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let size = Self.size, far: CGFloat = 100_000
        if home == .outside {
            curtain.frame = CGRect(x: -far, y: -far, width: 2 * far, height: far + ledge)
            curtain.bounds.origin = CGPoint(x: -far, y: -far)
        }
        for (block, layer) in marks {
            layer.path = Mark.of(block, isOnPower: isShortOfPower).path
            layer.fillColor = XiaoyuanLook.hot(isDark: isDark).cg
        }
        bolt.fillColor = XiaoyuanLook.plain(isDark: isDark).cg
        for layer in openEyes + lidLines + Array(marks.values) + [bolt] { layer.contentsScale = scale * 2 }

        let track = Track(frames: frames)
        track.set(face, "position.x") { $0.face.x }
        track.set(face, "position.y") { $0.face.y }
        track.set(face, "transform.scale") { $0.face.size / size }
        track.set(face, "opacity", isStepped: true) { ($0.spot == .bar) == (self.home == .bar) ? $0.face.opacity : 0 }
        track.set(ring, "borderWidth") { XiaoyuanLook.ring($0.face.size) * size / $0.face.size }
        track.set(eyes, "position.x") { $0.face.lookX * size }
        track.set(eyes, "position.y") { (XiaoyuanLook.eyeHeight + $0.face.lookY) * size }
        track.set(open, "transform.scale.y") { max(XiaoyuanLook.shut, $0.face.eyes) }
        track.set(open, "opacity", isStepped: true) { $0.face.eyes > XiaoyuanLook.shut ? 1 : 0 }
        track.set(lids, "opacity", isStepped: true) { $0.face.eyes > XiaoyuanLook.shut ? 0 : 1 }
        for line in lidLines { track.set(line, "lineWidth") { XiaoyuanLook.lid($0.face.size) * size / $0.face.size } }
        for (block, layer) in marks {
            let home = home
            func mark(_ frame: Stage.Frame) -> Stage.ShownMark? { (home == .bar ? frame.marks : frame.flying).first { $0.block == block } }
            track.set(layer, "opacity") { mark($0)?.opacity ?? 0 }
            track.follow(layer, "position.x") { mark($0)?.x }
            track.follow(layer, "position.y") { mark($0)?.y }
            track.follow(layer, "transform.scale") { mark($0)?.scale }
        }
        track.set(bolt, "opacity") { $0.bolt == nil ? 0 : $0.boltOpacity }
        track.follow(bolt, "position.x") { $0.bolt?.x }
        track.follow(bolt, "position.y") { $0.bolt?.y }
    }

    /// Hands one value of every frame to the system as one animation; one that never changes is just set.
    private struct Track {
        let frames: [Stage.Frame]
        let start = CACurrentMediaTime()

        func set(_ layer: CALayer, _ key: String, isStepped: Bool = false, _ value: (Stage.Frame) -> CGFloat) {
            let values = frames.map { Double(value($0)) }
            layer.removeAnimation(forKey: key)
            layer.setValue(values[values.count - 1], forKeyPath: key)
            guard values.contains(where: { $0 != values[0] }) else { return }
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.duration = Double(frames.count - (isStepped ? 0 : 1)) / Stage.framesPerSecond
            animation.calculationMode = isStepped ? .discrete : .linear
            animation.beginTime = layer.convertTime(start, from: nil)
            // Until the first frame is due it is as in the first.
            animation.fillMode = .backwards
            layer.add(animation, forKey: key)
        }

        /// For what is not there in every frame: in the others it waits where it will next be, or was last.
        func follow(_ layer: CALayer, _ key: String, _ value: (Stage.Frame) -> CGFloat?) {
            var next = frames.map(value)
            guard var last = next.lazy.compactMap({ $0 }).first else { return }
            for i in next.indices { if let there = next[i] { last = there } else { next[i] = last } }
            var i = 0
            set(layer, key) { _ in
                defer { i += 1 }
                return next[i]!
            }
        }
    }
}
