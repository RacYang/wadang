import AppKit

/// How the little one looks. The disc is a picture, never recoloured or squashed; its ring and its eyes
/// are drawn on it. It is built once at `Stage.large` and scaled.
nonisolated enum XiaoyuanLook {
    static let ink = PaperColor(0x3A342E)
    static let disc = CGImage.asset("XiaoyuanDisc")
    /// The picture's side, the ring at 1.
    static let discSide: CGFloat = 340 / 332
    /// How far left and right of the middle the eyes are, and how far up.
    static let eyes: [(x: CGFloat, side: CGFloat)] = [(-11.4 / 74.8, -1), (11.2 / 74.8, 1)]
    static let eyeHeight: CGFloat = -5.8 / 74.8
    private static let eye = CGSize(width: 3.6 / 74.8 * Stage.large, height: 4.2 / 74.8 * Stage.large)
    /// Less open than this they are shut.
    private static let shut: CGFloat = 0.14

    /// The marks, in red when something is wrong, else in the menu bar's ink.
    static func color(isHot: Bool, isDark: Bool) -> PaperColor { isHot ? PaperColor(isDark ? 0xFF7444 : 0xAE2B06) : PaperColor(isDark ? 0xFFFFFF : 0x1C1714) }

    /// The ring is thicker for its size the smaller it is, and grows inwards.
    static func ring(_ size: CGFloat) -> CGFloat { 1.3 + 0.5 * (size - Stage.small) / (Stage.large - Stage.small) }
    /// How thick the lines are that stand for eyes.
    static func line(_ eyes: Stage.Eyes, _ size: CGFloat) -> CGFloat {
        eyes == .weary ? size > 30 ? size / 30 : max(size / 20, 1) : size > 30 ? size / 37 : max(size / 21, 0.95)
    }

    /// How much there is of each pair of eyes: they fade into each other where they are, and any but
    /// the smiling ones shut the same way.
    static func share(of eyes: Stage.Eyes, in face: Stage.Face) -> CGFloat {
        func shown(_ own: Stage.Eyes) -> Stage.Eyes { own.isShut || own != .smiling && face.openness < shut ? .shut : own }
        let before = face.eyesBefore.map { shown($0) == eyes ? 1 - face.eyesShare : 0 } ?? 0
        return before + (shown(face.eyes) == eyes ? face.eyesBefore == nil ? 1 : face.eyesShare : 0)
    }
    /// The ones that are drawn; all that are shut are the same.
    static let drawn: [Stage.Eyes] = [.open, .smiling, .shut, .weary, .strained]

    /// Open eyes, filled: the lid hangs over them from the outer corner, straight across. Always as many
    /// points, so that the system can go from one to the next.
    static func openEye(_ side: CGFloat, openness: CGFloat, lid: CGFloat) -> CGPath {
        let lid = min(1, max(0, lid)), w = eye.width * (1 + 0.05 * min(1, lid / 0.06)), h = max(0.01, eye.height * openness)
        let from = asin(min(1, max(-1, (-eye.height + 1.05 * eye.height * lid) / h))), step = (.pi - 2 * from) / 4, reach = 4 / 3 * tan(step / 4)
        func point(_ a: CGFloat) -> CGPoint { CGPoint(x: w * cos(a), y: h * sin(a)) }
        let path = CGMutablePath(), turn = CGAffineTransform(rotationAngle: side * 0.5 * lid)
        path.move(to: point(from), transform: turn)
        for i in 0..<4 {
            let a = from + CGFloat(i) * step, b = a + step, p = point(a), q = point(b)
            path.addCurve(to: q, control1: CGPoint(x: p.x - reach * w * sin(a), y: p.y + reach * h * cos(a)),
                          control2: CGPoint(x: q.x + reach * w * sin(b), y: q.y - reach * h * cos(b)), transform: turn)
        }
        path.closeSubpath()
        return path
    }
    /// The others, lines with round ends.
    static func line(_ eyes: Stage.Eyes, side: CGFloat) -> CGPath {
        let path = CGMutablePath(), size = Stage.large
        func bow(_ half: CGFloat, _ end: CGFloat, _ middle: CGFloat, _ turn: CGFloat = 0) {
            let turn = CGAffineTransform(rotationAngle: turn)
            path.move(to: CGPoint(x: -half * size, y: end * size), transform: turn)
            path.addQuadCurve(to: CGPoint(x: half * size, y: end * size), control: CGPoint(x: 0, y: middle * size), transform: turn)
        }
        switch eyes {
        case .open: break
        case .smiling: bow(0.072, 0.024, -0.055)
        case .content, .shut: bow(0.072, -0.01, 0.06)
        case .weary: bow(0.066, -0.01, 0.045, side * 0.42)
        case .strained:
            let w = eye.width * 1.2 * side, h = eye.height * 0.95
            path.addLines(between: [CGPoint(x: w, y: -h), CGPoint(x: -w, y: 0), CGPoint(x: w, y: h)])
        }
        return path
    }
}

/// The little one and what it says as layers: they play a reel, and the system moves them. In the
/// stage's own coordinates.
@MainActor
final class XiaoyuanLayers {
    let root = CALayer()
    private let curtain = CALayer(), marksLayer = CALayer()
    private let face = CALayer(), disc = CALayer(), ring = CALayer(), eyes = CALayer()
    private let pairs: [(eyes: Stage.Eyes, pair: CALayer, each: [CAShapeLayer])]
    private var marks: [MarkKey: CAShapeLayer] = [:]
    private struct MarkKey: Hashable { let mark: Mark, isHot: Bool }

    private static let size = Stage.large

    init() {
        let size = Self.size, side = size * XiaoyuanLook.discSide, ink = XiaoyuanLook.ink.cg
        pairs = XiaoyuanLook.drawn.map { eyes in
            let pair = CALayer()
            let each = XiaoyuanLook.eyes.map { eye -> CAShapeLayer in
                let layer = CAShapeLayer()
                layer.position.x = eye.x * size
                layer.path = eyes == .open ? XiaoyuanLook.openEye(eye.side, openness: 1, lid: 0) : XiaoyuanLook.line(eyes, side: eye.side)
                (layer.fillColor, layer.strokeColor) = eyes == .open ? (ink, nil) : (nil, ink)
                (layer.lineCap, layer.lineJoin) = (.round, .round)
                pair.addSublayer(layer)
                return layer
            }
            return (eyes, pair, each)
        }
        root.anchorPoint = .zero
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.contents = XiaoyuanLook.disc
        disc.minificationFilter = .trilinear
        ring.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        ring.cornerRadius = size / 2
        ring.borderColor = ink
        pairs.forEach { eyes.addSublayer($0.pair) }
        [disc, ring, eyes].forEach(face.addSublayer)
        // What fades is one thing, not a disc with eyes showing through.
        face.allowsGroupOpacity = true
        curtain.anchorPoint = .zero
        curtain.addSublayer(face)
        [marksLayer, curtain].forEach(root.addSublayer)
    }

    /// Puts the stage's point `origin` at the layers' own corner, at `corner` of the one above.
    func place(origin: CGPoint, at corner: CGPoint) {
        (root.bounds, root.position) = (CGRect(origin: origin, size: .zero), corner)
    }

    /// Nothing to show here.
    func clear() {
        guard !root.isHidden else { return }
        root.isHidden = true
        ([face, ring, eyes] + pairs.flatMap { [$0.pair] + $0.each } + Array(marks.values)).forEach { $0.removeAllAnimations() }
    }

    /// Plays `reel`, which began at `start`, and stays as in its last frame. While it is behind a window
    /// nothing of it shows below `ledge`.
    func play(_ reel: Reel, from start: CFTimeInterval, ledge: CGFloat, isDark: Bool, scale: CGFloat) {
        clear()
        root.isHidden = false
        let size = Self.size, far: CGFloat = 10_000, isBehind = reel.frames[0].isBehind
        curtain.masksToBounds = isBehind
        curtain.frame = CGRect(x: -far, y: -far, width: 2 * far, height: far + (isBehind ? ledge : far))
        curtain.bounds.origin = CGPoint(x: -far, y: -far)
        pairs.flatMap(\.each).forEach { $0.contentsScale = scale * 2 }

        // As little as can be seen: a twenty-fifth of a point, in its own measure.
        let track = Track(reel: reel, start: start), least: CGFloat = 0.04, share = least / reel.frames[0].face.size
        track.set(face, "position.x", least) { $0.face.x }
        track.set(face, "position.y", least, breathless: { $0.breathless.y }) { $0.face.y }
        track.set(face, "transform.scale", share * reel.frames[0].face.size / size, breathless: { $0.breathless.size / size }) { $0.face.size / size }
        track.set(face, "transform.rotation.z", 0.3 * .pi / 180) { $0.face.tilt * .pi / 180 }
        track.set(face, "opacity", 0.02) { $0.face.opacity }
        track.set(ring, "borderWidth", share * size, breathless: { XiaoyuanLook.ring($0.breathless.size) * size / $0.breathless.size }) { XiaoyuanLook.ring($0.face.size) * size / $0.face.size }
        track.set(eyes, "position.x", share * size) { $0.face.lookX * size }
        // Following what comes in they go up and down all the time: at the pace of its breath too.
        track.set(eyes, "position.y", share * size, breathless: { ($0.breathless.lookY - $0.fall) * size }) { (XiaoyuanLook.eyeHeight + $0.face.lookY) * size }
        for (kind, pair, each) in pairs {
            track.set(pair, "opacity", 0.02) { XiaoyuanLook.share(of: kind, in: $0.face) }
            for (layer, eye) in zip(each, XiaoyuanLook.eyes) {
                if kind == .open {
                    track.setPath(layer) { XiaoyuanLook.openEye(eye.side, openness: $0.face.openness, lid: $0.face.lid) }
                } else {
                    track.set(layer, "lineWidth", share * size) { XiaoyuanLook.line(kind, $0.breathless.size) * size / $0.breathless.size }
                }
            }
        }
        for key in Set(reel.frames.flatMap { ($0.marks + $0.flying).map { MarkKey(mark: $0.mark, isHot: $0.isHot) } }) where marks[key] == nil {
            let layer = CAShapeLayer()
            (layer.path, layer.fillRule, layer.fillColor) = (key.mark.path, .evenOdd, nil)
            marks[key] = layer
            marksLayer.addSublayer(layer)
        }
        for (key, layer) in marks {
            layer.contentsScale = scale * 2
            layer.fillColor = XiaoyuanLook.color(isHot: key.isHot, isDark: isDark).cg
            // The latest, if one of the same is still on its way out.
            let there = reel.frames.map { frame in (frame.marks + frame.flying).last { $0.mark == key.mark && $0.isHot == key.isHot } }
            track.follow(layer, there)
        }
    }

    /// Hands each run of a value to the system as one animation.
    private struct Track {
        let reel: Reel, start: CFTimeInterval

        func set(_ layer: CALayer, _ key: String, _ least: CGFloat, breathless: ((Stage.Frame) -> CGFloat)? = nil, _ value: (Stage.Frame) -> CGFloat) {
            layer.setValue(value(reel.frames[reel.frames.count - 1]), forKeyPath: key)
            play(reel.runs(least: least, of: value, breathless: breathless), layer, key) { Double(value(reel.frames[$0])) }
        }

        func setPath(_ layer: CAShapeLayer, _ path: (Stage.Frame) -> CGPath) {
            layer.path = path(reel.frames[reel.frames.count - 1])
            play(reel.runs(least: 0.02, of: { $0.face.openness + 10 * $0.face.lid }), layer, "path") { path(reel.frames[$0]) }
        }

        /// In the frames a mark is not in it waits where it will next be, or was last.
        func follow(_ layer: CALayer, _ there: [Stage.ShownMark?]) {
            guard var last = there.lazy.compactMap({ $0 }).first else { return layer.opacity = 0 }
            let filled = there.map { mark -> Stage.ShownMark in
                if let mark { last = mark } else { last.opacity = 0 }
                return last
            }
            func set(_ key: String, _ least: CGFloat, _ value: (Stage.ShownMark) -> CGFloat) {
                let values = filled.map(value)
                layer.setValue(values[values.count - 1], forKeyPath: key)
                play(Reel.runs(least: least, in: values), layer, key) { Double(values[$0]) }
            }
            set("position.x", 0.04) { $0.x }
            set("position.y", 0.04) { $0.y }
            set("transform.scale", 0.005) { $0.scale }
            set("opacity", 0.02) { $0.opacity }
        }

        /// The last run goes first: until it is due it holds its first value, and so what the one before
        /// it ended with, and those added after it are on top of it while they last.
        private func play(_ runs: [Reel.Run], _ layer: CALayer, _ key: String, _ value: (Int) -> Any) {
            for (i, run) in runs.enumerated().reversed() {
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.values = run.range.map(value)
                animation.duration = Double(run.range.count - 1) / Reel.framesPerSecond
                animation.beginTime = layer.convertTime(start + Double(run.range.lowerBound) / Reel.framesPerSecond, from: nil)
                animation.fillMode = .backwards
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: run.rate, maximum: run.rate, preferred: run.rate)
                layer.add(animation, forKey: "\(key) \(i)")
            }
        }
    }
}
