import AppKit

/// One sheet of paper as layers, so that the system can move it from one shape to another by
/// itself: its shadows, the lit edge, and the sheet over it a little further from the light.
@MainActor
final class SheetLayers {
    let root = CALayer()
    private let shadows: [CAShapeLayer]
    private let edge = CAShapeLayer(), sheet = CAShapeLayer()

    init(_ shadow: PaperShadow) {
        shadows = shadow.layers.map { _ in CAShapeLayer() }
        for (layer, spec) in zip(shadows, shadow.layers) {
            layer.shadowOffset = CGSize(width: spec.x, height: spec.y)
            layer.shadowRadius = spec.blur / 2
            layer.shadowOpacity = Float(spec.alpha)
        }
        (shadows + [edge, sheet]).forEach(root.addSublayer)
        sheet.position = CGPoint(x: PaperCut.edgeOffset.dx, y: PaperCut.edgeOffset.dy)
    }

    /// Puts it into the shape and colour of `cut`, in `duration`. One with another number of points
    /// cannot be moved to and is changed at once.
    func show(_ cut: PaperCut, theme: PaperTheme, duration: CFTimeInterval) {
        let moves = sheet.path.map { $0.pointCount == cut.path.pointCount } ?? false, duration = moves ? duration : 0
        for (layer, spec) in zip(shadows, cut.shadow.layers) {
            layer.shadowColor = theme.shade.cg
            layer.shadowOpacity = Float(min(1, spec.alpha * PaperShadow.strength(theme)))
            layer.change(\.shadowPath, "shadowPath", to: cut.path, duration)
        }
        for (layer, color) in [(edge, cut.color.lit(PaperCut.edge(cut.light, theme))), (sheet, cut.color)] {
            layer.change(\.path, "path", to: cut.path, duration)
            layer.change(\.fillColor, "fillColor", to: color.cg, duration)
        }
    }
}

protocol Moving {}
extension CALayer: Moving {}

extension Moving where Self: CALayer {
    /// Sets a property and plays the way there from where it is seen now.
    func change<Value>(_ property: ReferenceWritableKeyPath<Self, Value>, _ key: String, to value: Value, _ duration: CFTimeInterval) {
        let from = (presentation() ?? self).value(forKeyPath: key)
        self[keyPath: property] = value
        guard duration > 0, let from else { return removeAnimation(forKey: key) }
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(animation, forKey: key)
    }
}

extension CGPath {
    var pointCount: Int {
        var count = 0
        applyWithBlock { count += $0.pointee.type == .closeSubpath ? 1 : 0; count += [1, 1, 2, 3, 0][Int($0.pointee.type.rawValue)] }
        return count
    }
}

/// The panel's papers on screen. Everything that stands still is one picture each; only the sheets
/// in the windows and the strips in a list are shapes, and those are moved by the system, so between
/// two readings nothing is drawn.
final class PanelCanvas: NSView {
    /// How long a sheet takes to its new height and a list to come or go.
    static let turn: CFTimeInterval = 0.32
    /// The hand-cut edge goes a little past the panel's size.
    static let margin: CGFloat = 3

    private struct Window {
        let holder = CALayer(), floor = CALayer(), eave = CALayer(), ink = CALayer()
        let back = SheetLayers(.lie), front = SheetLayers(.lie), bolt = SheetLayers(.cut), pace = SheetLayers(.cut)
    }

    private final class ListLayers {
        let papers = CALayer(), ink = CALayer()
        var strips: [(holder: CALayer, slit: CAShapeLayer, sheet: SheetLayers)] = []
        var kind: PanelList.Kind?
        /// What the two pictures are of.
        var drawn: (papers: [PaperCut], ink: [PaperCut]) = ([], [])
    }

    private let root = CALayer(), windowsLayer = CALayer(), cardLayer = CALayer(), openCardLayer = CALayer(), listPapers = CALayer(), grain = CALayer()
    private let inks = CALayer(), clockInk = CALayer(), listInks = CALayer()
    private var windows: [Block: Window] = [:]
    private var listLayers: ListLayers?

    private var content: PanelContent?
    private(set) var list: PanelList?
    /// The right half is given over to something that is not drawn here: the list of zones.
    private var isCleared = false
    private var scene: PanelScene?
    private var scale: CGFloat = 2

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        root.isGeometryFlipped = true
        layer = root
        wantsLayer = true
        for layer in [windowsLayer, cardLayer, openCardLayer, listPapers, grain, inks, clockInk, listInks] { root.addSublayer(layer) }
        openCardLayer.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    // MARK: what is shown

    /// Shows `content` with `list` open, or with the right half cleared. Laid out anew, nothing moves.
    func show(_ content: PanelContent, list: PanelList?, isCleared: Bool, theme: PaperTheme, scale: CGFloat, moves: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let layout = content.layout, isNew = scene?.layout != layout || scene?.theme != theme || self.scale != scale
        let duration = moves && !isNew ? Self.turn : 0
        if isNew { layOut(PanelScene(layout: layout, theme: theme), scale) }
        guard let scene else { return }
        let isOpen = list != nil || isCleared, stays: Set<Block> = layout.keepsFirst ? [layout.places[0].block] : []
        var content = content
        for (face, place) in zip(content.faces.sorted(by: { $0.block < $1.block }), layout.places) {
            let before = isNew ? nil : self.content?.faces.first { $0.block == face.block }
            // Under an open list it is out of sight: it catches up when that goes.
            if isOpen, !isNew, !stays.contains(face.block), let before {
                if let i = content.faces.firstIndex(where: { $0.block == face.block }) { content.faces[i] = before }
            } else if before != face {
                show(face, before: before, at: place, scene, duration)
            }
        }
        if isNew || content.clock != self.content?.clock {
            draw(content.clock.map { PanelInk(theme: theme).clock($0, layout) } ?? [], in: clockInk, CGRect(origin: .zero, size: layout.size), scene)
        }
        self.content = content
        showList(list, scene, duration, isNew: isNew)
        (self.list, self.isCleared) = (list, isCleared)
        fade(openCardLayer, to: isOpen ? 1 : 0, duration)
        fade(clockInk, to: isOpen ? 0 : 1, duration)
        for (block, window) in windows { fade(window.ink, to: stays.contains(block) || !isOpen ? 1 : 0, duration) }
    }

    private func fade(_ layer: CALayer, to opacity: Float, _ duration: CFTimeInterval) {
        if layer.opacity != opacity { layer.change(\.opacity, "opacity", to: opacity, duration) }
    }

    // MARK: what stands still

    private func layOut(_ scene: PanelScene, _ scale: CGFloat) {
        (self.scene, self.scale) = (scene, scale)
        windows.values.forEach {
            $0.holder.removeFromSuperlayer()
            $0.ink.removeFromSuperlayer()
        }
        windows = [:]
        let open = CGRect(origin: .zero, size: scene.layout.openSize).insetBy(dx: -Self.margin, dy: -Self.margin)
        for place in scene.layout.places {
            let window = Window(), clip = WindowShapes(place: place).clip
            // Inside, everything is at the panel's own coordinates.
            window.holder.frame = clip
            window.holder.bounds = clip
            window.holder.masksToBounds = true
            window.holder.cornerRadius = WindowShapes.clipRadius
            (window.floor.frame, window.eave.frame, window.ink.frame) = (clip, clip, place.box)
            for layer in [window.floor, window.back.root, window.front.root, window.bolt.root, window.pace.root, window.eave] { window.holder.addSublayer(layer) }
            windowsLayer.addSublayer(window.holder)
            inks.addSublayer(window.ink)
            windows[place.block] = window
        }
        for (layer, isOpen) in [(cardLayer, false), (openCardLayer, true)] {
            let card = scene.card(isOpen: isOpen)
            layer.frame = open
            layer.contentsScale = scale
            layer.contents = PaperPainter.image(open, scale: scale) { ctx in
                // Its shadow falls into the holes; the one on what is behind the panel is in a
                // window of its own, under this one.
                ctx.addPath(PanelScene.card(isOpen ? scene.layout.openSize : scene.layout.size))
                ctx.clip()
                PaperPainter.draw(card, in: ctx, theme: scene.theme)
            }
        }
        grain.frame = open
        grain.contentsScale = scale
        grain.contents = PaperPainter.image(open, scale: scale) { PaperPainter.drawGrain(over: PanelScene.card(scene.layout.openSize), in: $0, theme: scene.theme) }
    }

    /// The panel's shadow on what is behind it, as a picture of `rect`.
    static func shadow(of size: CGSize, theme: PaperTheme, in rect: CGRect, scale: CGFloat) -> CGImage? {
        PaperPainter.image(rect, scale: scale) {
            PaperPainter.drawShadow(PaperCut(path: PanelScene.card(size), color: theme.card, shadow: .hang), in: $0, theme: theme, under: true)
        }
    }

    private func draw(_ cuts: [PaperCut], in layer: CALayer, _ rect: CGRect, _ scene: PanelScene, _ duration: CFTimeInterval = 0) {
        layer.frame = rect
        layer.contentsScale = scale
        layer.change(\.contents, "contents", to: PaperPainter.image(rect, scale: scale) { PaperPainter.draw(cuts, in: $0, theme: scene.theme) }, duration)
    }

    // MARK: a block

    private func show(_ face: BlockFace, before: BlockFace?, at place: PanelLayout.Place, _ scene: PanelScene, _ duration: CFTimeInterval) {
        guard let window = windows[face.block] else { return }
        let theme = scene.theme, papers = scene.papers(face), shapes = WindowShapes(place: place)
        let look = before.map { ($0.tone, $0.figure == .torn) }
        if look == nil || look! != (face.tone, face.figure == .torn) {
            window.floor.change(\.backgroundColor, "backgroundColor", to: papers.floor.cg, duration)
            draw([scene.eave(face, at: place)], in: window.eave, shapes.clip, scene, duration)
        }
        let sheets = shapes.sheets(face.level, second: face.second)
        window.back.show(PaperCut(path: sheets.back, color: papers.back, shadow: .lie), theme: theme, duration: duration)
        window.front.show(PaperCut(path: sheets.front, color: papers.front, shadow: .lie), theme: theme, duration: duration)
        // Above both, and the eave above all.
        (window.back.root.zPosition, window.bolt.root.zPosition, window.pace.root.zPosition, window.eave.zPosition) = (sheets.backIsOnTop ? 1 : 0, 2, 2, 3)
        window.front.root.zPosition = 0.5
        let marks = scene.marks(face, at: place)
        for (layer, mark) in [(window.bolt, marks.bolt), (window.pace, marks.pace)] {
            if let mark { layer.show(mark, theme: theme, duration: layer.root.isHidden ? 0 : duration) }
            layer.root.isHidden = mark == nil
        }
        if before == nil || (before!.figure, before!.name, before!.leader, before!.link) != (face.figure, face.name, face.leader, face.link) || before!.opens != face.opens {
            draw(PanelInk(theme: theme).block(face, at: place), in: window.ink, place.box, scene)
        }
    }

    // MARK: a list

    private func showList(_ next: PanelList?, _ scene: PanelScene, _ duration: CFTimeInterval, isNew: Bool) {
        guard isNew || next != list else { return }
        guard let next else {
            if let listLayers { leave(listLayers, duration) }
            listLayers = nil
            return
        }
        let isSame = !isNew && next.kind == listLayers?.kind
        if !isSame {
            if let listLayers { leave(listLayers, duration) }
            let layers = ListLayers()
            listPapers.addSublayer(layers.papers)
            listInks.addSublayer(layers.ink)
            listLayers = layers
        }
        guard let layers = listLayers else { return }
        let drawing = ListDrawing(next, in: scene.layout.list, theme: scene.theme), area = scene.layout.list.insetBy(dx: -10, dy: -10)
        // The slits stay the same from one reading to the next, and often the print does too.
        if drawing.papers != layers.drawn.papers { draw(drawing.papers, in: layers.papers, area, scene) }
        if drawing.ink != layers.drawn.ink { draw(drawing.ink, in: layers.ink, area, scene) }
        layers.drawn = (drawing.papers, drawing.ink)
        while layers.strips.count > drawing.strips.count { layers.strips.removeLast().holder.removeFromSuperlayer() }
        for (i, strip) in drawing.strips.enumerated() {
            let isFirst = i == layers.strips.count
            if isFirst {
                let added = (holder: CALayer(), slit: CAShapeLayer(), sheet: SheetLayers(.cut))
                // At the panel's own coordinates, like everything else.
                added.holder.frame = CGRect(origin: CGPoint(x: -area.minX, y: -area.minY), size: scene.layout.openSize)
                added.holder.mask = added.slit
                added.holder.addSublayer(added.sheet.root)
                layers.papers.addSublayer(added.holder)
                layers.strips.append(added)
            }
            let layer = layers.strips[i]
            layer.slit.path = strip.slit
            layer.sheet.show(PaperCut(path: strip.path, color: strip.color, shadow: .cut), theme: scene.theme, duration: isFirst ? 0 : duration)
        }
        layers.kind = next.kind
        if !isSame, duration > 0 {
            for layer in [layers.papers, layers.ink] {
                layer.opacity = 0
                layer.change(\.opacity, "opacity", to: 1, duration)
            }
        }
    }

    private func leave(_ layers: ListLayers, _ duration: CFTimeInterval) {
        for layer in [layers.papers, layers.ink] {
            guard duration > 0 else { layer.removeFromSuperlayer(); continue }
            layer.change(\.opacity, "opacity", to: 0, duration)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { layer.removeFromSuperlayer() }
        }
    }
}
