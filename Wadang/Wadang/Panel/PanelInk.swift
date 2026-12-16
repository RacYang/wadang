import CoreGraphics

/// What is printed or stuck on top of the panel: figures, names, signs. Nothing here moves with a
/// reading; a block's words are all on its eave.
nonisolated struct PanelInk {
    let theme: PaperTheme

    private func plain(_ path: CGPath, _ color: PaperColor, opacity: CGFloat = 1) -> PaperCut { PaperCut(path: path, color: color, opacity: opacity) }
    /// A figure is cut out and stuck on; words are printed.
    private func stuck(_ path: CGPath, _ color: PaperColor, seed: Int) -> PaperCut {
        PaperCut(path: PaperPath.hand(path, 0.06, seed: seed), color: color, shadow: .cut)
    }

    // MARK: a block

    func block(_ face: BlockFace, at place: PanelLayout.Place) -> [PaperCut] {
        let role = place.role, box = place.box, left = box.minX + role.left, base = box.minY + role.top + role.figure, right = box.maxX - 14
        var cuts: [PaperCut] = [], figureEnd = left
        switch face.figure {
        case .torn: cuts.append(plain(Lettering.name("断网", size: 34).path.moved(left - 1, base - 4), theme.on))
        case .dash: cuts.append(plain(PaperPath.rect(left, base - role.figure * 0.52, role.figure * 0.62, role.figure * 0.16, r: 2), theme.on))
        case .number(let text):
            let isLong = role == .wide && text.count > 2 && !text.contains(".")
            let path = (isLong ? Lettering.narrowFigure(text, height: role.figure) : Lettering.figure(text, height: role.figure)).from(left, base)
            figureEnd = path.boundingBoxOfPath.maxX
            cuts.append(stuck(path, theme.on, seed: 40))
        }
        guard place.block != .network else { return cuts + network(face, left, base, right, box, role) }

        let moreWidth: CGFloat = face.opens == nil ? 0 : 11
        var name = Lettering.name(face.name, size: role.name), x = left + 1, y = base + role.name + (role == .small ? 4 : 5)
        // Set narrower where a long name leaves too little room.
        let room = role == .wide ? right - moreWidth - 10 - (face.figure == .dash ? box.minX : figureEnd) : role == .small ? 52 : .infinity
        let isNarrow = name.box.width > room
        if isNarrow { name = Lettering.name(face.name, size: min(role.name, role == .small ? 12 : 13), width: 72) }
        // Beside "100" a little smaller as well, but never under 11.
        if role == .wide, name.box.width > room { name = Lettering.name(face.name, size: max(11, 13 * room / name.box.width), width: 72) }
        if role == .wide { (x, y) = (right - moreWidth - name.box.maxX, base) }
        cuts.append(plain(name.path.moved(x, y), theme.on))
        if face.opens != nil {
            let end = isNarrow ? name.box.maxX : name.advance
            cuts.append(plain(Signs.more(x + end + (end < 58 ? 6 : 3.5), y - role.name * 0.36, scale: role == .small ? 0.75 : 0.85), theme.on))
        }
        if role == .big, let leader = face.leader {
            let amount = Lettering.name(" " + leader.amount, size: 15, weight: 600)
            let who = Lettering.name(leader.name, size: 15, weight: 600, within: box.width - 2 * role.left - amount.box.maxX)
            cuts.append(plain(who.path.moved(x, y + 21), theme.on))
            cuts.append(plain(amount.path.moved(x + who.box.maxX, y + 21), theme.on))
        }
        return cuts
    }

    /// The unit, and how the Mac is connected: the network is not opened.
    private func network(_ face: BlockFace, _ left: CGFloat, _ base: CGFloat, _ right: CGFloat, _ box: CGRect, _ role: PanelLayout.Role) -> [PaperCut] {
        guard face.figure != .torn else {
            return [plain(Signs.offline.moved(right - 18, box.minY + role.top + role.figure / 2), theme.on)]
        }
        var cuts: [PaperCut] = []
        if face.figure != .dash {
            cuts.append(role == .big ? plain(Lettering.name(face.name, size: 15).path.moved(left + 1, base + 20), theme.on)
                : plain(Lettering.name(face.name, size: 13).to(right, base), theme.on))
        }
        let x = right - 12, y = role == .big ? base + 15 : box.minY + role.top + 9.5
        switch face.link?.kind {
        case .wired: cuts.append(plain(Signs.wired.moved(x, y), theme.on))
        case .wifi(let bars): cuts += Signs.wifi.enumerated().map { plain($1.moved(x, y), theme.on, opacity: $0 < bars ? 1 : 0.35) }
        case nil: cuts += Signs.wifi.map { plain($0.moved(x, y), theme.on, opacity: 0.45) }
        }
        if face.link?.isTunneled == true { cuts.append(plain(Signs.arch.moved(x, y), theme.on)) }
        return cuts
    }

    // MARK: the time

    func clock(_ clock: ClockFace, _ layout: PanelLayout) -> [PaperCut] {
        guard let (left, right) = layout.timeLine else {
            let city = Lettering.name(clock.city, size: 14, within: layout.size.width - 50)
            return [stuck(Lettering.figure(clock.time, height: 40).from(17, 56), theme.ink, seed: 41), plain(city.path.moved(19, 80), theme.ink),
                    plain(Signs.more(19 + city.advance + 7, 75, scale: 0.85), theme.dim)]
        }
        let time = Lettering.figure(clock.time, height: 19).from(left, 34)
        let city = Lettering.name(clock.city, size: 13, within: right - 11 - time.boundingBoxOfPath.maxX - 10)
        return [stuck(time, theme.ink, seed: 41), plain(city.path.moved(right - 11 - city.advance, 33), theme.ink), plain(Signs.more(right - 6, 28.5, scale: 0.8), theme.dim)]
    }

    /// The clear space between the time and the city, left to right.
    static func clearing(_ clock: ClockFace, _ layout: PanelLayout) -> ClosedRange<CGFloat>? {
        guard layout.timeLine != nil else { return nil }
        let cuts = PanelInk(theme: .light).clock(clock, layout)
        let from = cuts[0].path.boundingBoxOfPath.maxX, to = cuts[1].path.boundingBoxOfPath.minX
        return to > from ? from...to : nil
    }
}

/// A list drawn: the papers under the grain, the strips that come out as far as their readings, the
/// print on top, and where a click leads on.
nonisolated struct ListDrawing {
    struct Strip {
        /// The slit it shows in.
        let slit: CGPath
        let path: CGPath
        let color: PaperColor
    }

    private(set) var papers: [PaperCut] = []
    private(set) var strips: [Strip] = []
    private(set) var ink: [PaperCut] = []
    /// Where each row that opens something is.
    private(set) var links: [(box: CGRect, kind: PanelList.Kind)] = []
    /// Each row, for VoiceOver.
    private(set) var rows: [CGRect] = []

    private let theme: PaperTheme, x: CGFloat, y: CGFloat, w: CGFloat
    private var hot: PaperColor { theme.strip(theme.alert) }

    init(_ list: PanelList, in box: CGRect, theme: PaperTheme) {
        (self.theme, x, y, w) = (theme, box.minX, box.minY, box.width)
        header(list)
        let color = theme.strip(list.block == .load ? theme.load : list.block == .battery ? theme.battery : theme.quota)
        let count = CGFloat(list.rows.count)
        let (top, step): (CGFloat, CGFloat) = switch list.kind {
        case .load: (40, 46)
        case .battery: (124, 36.5)
        default: (50, min(74, 182 / max(1, count - 1)))
        }
        if let flow = list.flow { draw(flow, color) }
        for (i, row) in list.rows.enumerated() { draw(row, i, y + top + CGFloat(i) * step, step, color) }
    }

    /// Where a click goes one step back.
    static func back(in box: CGRect) -> CGRect { CGRect(x: box.minX - 8, y: box.minY - 8, width: box.width, height: 38) }

    private mutating func print(_ path: CGPath, _ color: PaperColor) { ink.append(PaperCut(path: path, color: color)) }
    private mutating func figure(_ text: String, height: CGFloat, right: CGFloat, _ baseline: CGFloat, _ color: PaperColor, seed: Int) -> CGFloat {
        let run = Lettering.figure(text, height: height)
        ink.append(PaperCut(path: PaperPath.hand(run.to(right, baseline), 0.05, seed: seed), color: color))
        return run.box.width
    }

    private mutating func header(_ list: PanelList) {
        print(Signs.back(x + 1, y + 14.5), theme.ink)
        print(Lettering.name(list.title, size: 15).path.moved(x + 15, y + 20), theme.ink)
        if let text = list.figure { _ = figure(text, height: 17, right: x + w, y + 23, theme.ink, seed: 9) }
        if let note = list.note { print(Lettering.name(note, size: 13.5, weight: 600).path.moved(x + 1, y + 49), theme.dim) }
    }

    private mutating func draw(_ row: PanelList.Row, _ i: Int, _ top: CGFloat, _ step: CGFloat, _ color: PaperColor) {
        let ink = row.tone == .alert ? hot : theme.ink, base = top + 14
        var room = w - 1
        if let text = row.figure {
            let unit = row.unit.map { Lettering.name($0, size: 12) }
            if let unit { print(unit.path.moved(x + w - unit.advance, base), theme.dim) }
            let unitWidth = unit.map { $0.advance + 3 } ?? 0
            room -= unitWidth + figure(text, height: 13.5, right: x + w - unitWidth, base, ink, seed: 70 + i)
        } else {
            print(PaperPath.rect(x + w - 11, top + 7, 11, 3, r: 1.5), theme.dim)
            room -= 11
        }
        let name = Lettering.name(row.name, size: 14, within: room - 10 - (row.opens == nil ? 0 : 12))
        print(name.path.moved(x + 1, base), ink)
        if row.opens != nil { print(Signs.more(x + name.advance + 7, top + 9, scale: 0.8), theme.dim) }
        let stripColor = switch row.tone {
        case .strip: color
        case .rest: theme.dim
        case .alert: hot
        }
        strip(y: top + 20, share: row.share, stripColor, seed: 80 + 3 * i)
        if let pace = row.pace {
            let at = x + w * pace
            print(PaperPath.polygon((at - 4.6, top + 35), (at, top + 27.5), (at + 4.6, top + 35)), theme.dim)
        }
        let box = CGRect(x: x - 6, y: top - 5, width: w + 12, height: min(step, 46))
        rows.append(box)
        if let kind = row.opens { links.append((box, kind)) }
    }

    /// A slit in the card with a strip of paper coming out of its left end.
    private mutating func strip(y: CGFloat, share: Double, _ color: PaperColor, seed: Int) {
        let h: CGFloat = 8, slit = PaperPath.hand(PaperPath.rect(x, y, w, h, r: h / 2), 0.12, seed: seed)
        papers.append(PaperCut(path: slit, color: theme.track))
        // One strip pushed along, so it keeps its shape.
        let length = w + 16, out = share > 0 ? max(h * 0.9, w * min(1, share)) : -6
        let whole = PaperPath.hand(PaperPath.rect(x - length, y - 2, length, h + 4, r: (h + 4) / 2), 0.12, seed: seed + 1)
        strips.append(Strip(slit: slit, path: whole.moved(out, 0), color: color))
    }

    /// The power's way through the Mac: a band as wide as its watts, in from the charger and out to use.
    private mutating func draw(_ flow: PanelList.Flow, _ color: PaperColor) {
        let top = y + 88, h: CGFloat = 24, middle = top + h / 2, base = top - 8
        let slit = PaperPath.hand(PaperPath.rect(x, top, w, h, r: h / 2), 0.12, seed: 31)
        papers.append(PaperCut(path: slit, color: theme.track))
        func half(_ watts: Double) -> CGFloat { 2.3 * (1 + 4 * pow(watts / 100, 0.6)) }
        let out = flow.use.map(half) ?? 0, into = flow.supply.map(half) ?? out
        if flow.use != nil || flow.supply != nil {
            let from = x + w * 0.44, to = x + w * 0.60, end = flow.use == nil ? into : out, path = CGMutablePath()
            path.move(to: CGPoint(x: x - 4, y: middle - into))
            path.addLine(to: CGPoint(x: from, y: middle - into))
            path.addCurve(to: CGPoint(x: to, y: middle - end), control1: CGPoint(x: from + 14, y: middle - into), control2: CGPoint(x: to - 14, y: middle - end))
            path.addLine(to: CGPoint(x: x + w + 4, y: middle - end))
            path.addLine(to: CGPoint(x: x + w + 4, y: middle + end))
            path.addLine(to: CGPoint(x: to, y: middle + end))
            path.addCurve(to: CGPoint(x: from, y: middle + into), control1: CGPoint(x: to - 14, y: middle + end), control2: CGPoint(x: from + 14, y: middle + into))
            path.addLine(to: CGPoint(x: x - 4, y: middle + into))
            path.closeSubpath()
            strips.append(Strip(slit: slit, path: PaperPath.hand(path, 0.15, seed: 33), color: color))
        }
        func watts(_ amount: Double) -> String { "\(Int(amount.rounded()))" }
        if let supply = flow.supply {
            let ink = flow.isShort ? hot : theme.ink, run = Lettering.figure(watts(supply), height: 13.5)
            print(Signs.plug.moved(x + 7, base - 5.5), ink)
            print(PaperPath.hand(run.from(x + 18, base), 0.05, seed: 5), ink)
            print(Lettering.name("W", size: 12).path.moved(x + 18 + run.box.width + 4, base), ink)
        }
        if let use = flow.use {
            let unit = Lettering.name("W", size: 12)
            print(unit.path.moved(x + w - unit.advance, base), theme.ink)
            _ = figure(watts(use), height: 13.5, right: x + w - 15, base, theme.ink, seed: 6)
        }
    }
}
