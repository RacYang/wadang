import CoreGraphics

/// Everything on the panel at a moment.
nonisolated struct PanelContent: Equatable, Sendable {
    /// In the panel's order.
    var faces: [BlockFace]
    /// Nil when the clock is off.
    var clock: ClockFace?

    var layout: PanelLayout { PanelLayout(faces.map(\.block), hasTime: clock != nil) }
}

/// The panel worked out as papers. The live panel keeps these as layers so the sheets can move; a
/// picture of it is drawn from the same ones.
nonisolated struct PanelScene {
    let layout: PanelLayout
    let theme: PaperTheme

    /// The card's outline for a size.
    static func card(_ size: CGSize) -> CGPath {
        PaperPath.hand(PaperPath.rect(0, 0, size.width, size.height, r: 22), 0.22, seed: 1)
    }

    /// The card with a hole for each block, or, with a list open, only for the one that stays.
    func card(isOpen: Bool) -> PaperCut {
        let sheet = CGMutablePath()
        sheet.addPath(Self.card(isOpen ? layout.openSize : layout.size))
        for place in isOpen ? Array(layout.places.prefix(layout.keepsFirst ? 1 : 0)) : layout.places { PaperPath.addHole(WindowShapes(place: place).hole, to: sheet) }
        return PaperCut(path: sheet, color: theme.card, shadow: .hang, light: 0.3)
    }

    func papers(_ face: BlockFace) -> PaperTheme.Window {
        switch face.tone {
        case .alert: return theme.alert
        case .faint: return theme.faint
        case .plain:
            switch face.block {
            case .load: return theme.load
            case .network: return theme.network
            case .battery: return theme.battery
            case .quota: return theme.quota
            }
        }
    }

    func eave(_ face: BlockFace, at place: PanelLayout.Place) -> PaperCut {
        PaperCut(path: WindowShapes(place: place).eave(isTorn: face.figure == .torn), color: papers(face).eave, shadow: .lift, light: 0.35)
    }

    /// The bolt, when on the charger, and the mark of the pace, when there is one.
    func marks(_ face: BlockFace, at place: PanelLayout.Place) -> (bolt: PaperCut?, pace: PaperCut?) {
        let shapes = WindowShapes(place: place), papers = papers(face), shows = (face.level ?? 0) > 0
        return (shows && face.isOnPower ? PaperCut(path: shapes.bolt, color: papers.eave, shadow: .cut) : nil,
                shows ? face.pace.map { PaperCut(path: shapes.pace($0), color: theme.isDark ? theme.on : papers.eave, shadow: .cut) } : nil)
    }

    // MARK: a picture

    /// Draws the whole panel, its shadow on what is behind it as well.
    func draw(_ content: PanelContent, list: PanelList? = nil, in ctx: CGContext) {
        let ink = PanelInk(theme: theme), isOpen = list != nil
        let shown = Array(zip(content.faces.sorted { $0.block < $1.block }, layout.places)).prefix(isOpen ? (layout.keepsFirst ? 1 : 0) : 4)
        let size = isOpen ? layout.openSize : layout.size, card = card(isOpen: isOpen)
        for (face, place) in shown {
            let shapes = WindowShapes(place: place), papers = papers(face), sheets = shapes.sheets(face.level, second: face.second), marks = marks(face, at: place)
            let back = PaperCut(path: sheets.back, color: papers.back, shadow: .lie), front = PaperCut(path: sheets.front, color: papers.front, shadow: .lie)
            ctx.saveGState()
            ctx.addPath(shapes.clipPath)
            ctx.clip()
            ctx.setFillColor(papers.floor.cg)
            ctx.fill(shapes.clip)
            PaperPainter.draw((sheets.backIsOnTop ? [front, back] : [back, front]) + [marks.bolt, marks.pace].compactMap { $0 } + [eave(face, at: place)], in: ctx, theme: theme)
            ctx.restoreGState()
        }
        PaperPainter.draw(card, in: ctx, theme: theme)
        let drawing = list.map { ListDrawing($0, in: layout.list, theme: theme) }
        if let drawing {
            PaperPainter.draw(drawing.papers, in: ctx, theme: theme)
            for strip in drawing.strips {
                ctx.saveGState()
                ctx.addPath(strip.slit)
                ctx.clip()
                PaperPainter.draw(PaperCut(path: strip.path, color: strip.color, shadow: .cut), in: ctx, theme: theme)
                ctx.restoreGState()
            }
        }
        PaperPainter.drawGrain(over: Self.card(size), in: ctx, theme: theme)
        for (face, place) in shown { PaperPainter.draw(ink.block(face, at: place), in: ctx, theme: theme) }
        if !isOpen, let clock = content.clock { PaperPainter.draw(ink.clock(clock, layout), in: ctx, theme: theme) }
        if let drawing { PaperPainter.draw(drawing.ink, in: ctx, theme: theme) }
    }
}
