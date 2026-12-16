import CoreGraphics

/// What the little one does: it sits right of the time in the menu bar, tosses a mark over the time
/// for each thing that wants a look, hops down behind the first window when the panel opens, and minds
/// the pointer. It can move, look, blink and grow; it is never squashed and never turned.
///
/// All of it is worked out here, without drawing: `step` moves time on, `frame` says where
/// everything is. A value, so what will happen can be played out ahead on a copy. Lengths are in
/// points, y down from the top of the screen.
nonisolated struct Stage: Sendable {
    // MARK: places

    /// Where things are on the screen.
    struct Place: Equatable, Sendable {
        /// In the menu bar, its right end and the middle of the bar. It never leaves this place there.
        var right: CGFloat = 0
        /// The time and the space between the two, left of it; 0 with the clock off. The marks are
        /// left of that, so whatever comes or goes, the time stays.
        var time: CGFloat = 0
        var middle: CGFloat = 12
        /// In the panel, where its middle is, and the edge it looks over: nothing of it shows below.
        var seat = CGPoint.zero
        var ledge: CGFloat = 0
        /// The middle of each window.
        var windows: [Block: CGPoint] = [:]
    }

    /// Its size in the menu bar and in the panel.
    static let small: CGFloat = 20, large: CGFloat = 42
    /// From the left: no connection comes first.
    static let order: [Block] = [.network, .load, .battery, .quota]
    /// Between marks, and between the last one and the time.
    private static let gap: CGFloat = 1.6, timeGap: CGFloat = 4
    /// How much of the bolt shows behind it, on the side of the time.
    private static let boltWidth: CGFloat = 5.4
    /// Between the time and it: the bolt and a little space, always there.
    static let boltRoom: CGFloat = 7
    /// How high a mark flies over the time: just clear of the digits.
    private static let toss: CGFloat = 8.2
    /// The farthest its eyes go, of its size. Small it looks farther, or it could not be told.
    private static func reach(_ size: CGFloat) -> CGFloat { 0.1 - 0.038 * (size - small) / (large - small) }
    /// How high a hop goes: as low as a hop goes at all, so that it stays on the screen and off the
    /// icons next to it.
    private static let arc: CGFloat = 12

    enum Spot: Sendable { case bar, panel, between }

    // MARK: state

    /// No motion at all: everything is at once where it would come to.
    var isStill = false
    var isNight = false
    /// The battery's mark is the one for losing charge on the charger.
    private(set) var isShortOfPower = false
    var place = Place()

    private(set) var isPlugged = false
    private(set) var isKnown = true
    private(set) var isOpen = false
    private(set) var spot = Spot.bar
    /// What wants a look, and which of it has its mark out.
    private(set) var troubles: [Block] = []
    private(set) var held: [Block] = []
    private(set) var isHovered = false
    /// The window it sits behind is gone: a list is open.
    private(set) var isDucked = false

    private var time = 0.0
    private var up = Motion(0), lookX = Motion(0), lookY = Motion(0), eyes = Motion(1), presence = Motion(1), bolt = Motion(0)
    private var sink = Motion(0), sway = Motion(0), leap = Motion(0)
    /// How far each mark is on its way from behind it to its place, and how far from the time that is.
    private var marks: [Block: Motion] = Dictionary(uniqueKeysWithValues: order.map { ($0, Motion(0)) })
    private var slots: [Block: Motion] = Dictionary(uniqueKeysWithValues: order.map { ($0, Motion(0)) })

    /// What a hop between the bar and the panel started from.
    private var origin = Face()
    private var target = Spot.bar
    private var pokes: [Double] = []

    private struct Flight: Sendable {
        let block: Block
        let start: Double
        let x, y, scale: CGFloat
    }
    private static let flight = 0.3
    private var flights: [Flight] = []

    /// Something to do later. What is `.mood` is dropped when something else comes up.
    private enum Later: Sendable { case calm, blink, uncover(isLast: Bool), land, doze, arrive, show(Block), forgive, soothe }
    private enum Kind: Sendable { case mood, hop }
    private var later: [(at: Double, what: Later, kind: Kind)] = []

    var isMoving: Bool {
        !later.isEmpty || !flights.isEmpty || marks.values.contains(where: \.isMoving) || slots.values.contains(where: \.isMoving)
            || [up, lookX, lookY, eyes, presence, bolt, sink, sway, leap].contains(where: \.isMoving)
    }
    private var isLeaping: Bool { later.contains { $0.kind == .hop } }

    /// From the last mark to the time, or with the clock off to it.
    private var markGap: CGFloat { place.time == 0 ? Self.gap : Self.timeGap }
    private func width(_ mark: Block) -> CGFloat { Mark.of(mark, isOnPower: isShortOfPower).width * Mark.scale }

    /// What the item needs besides the time and itself, in whole points: the marks. With the clock
    /// off the bolt has nothing else to stand in.
    var room: CGFloat {
        let marks = spot == .bar ? held : troubles
        guard !marks.isEmpty else { return isPlugged && place.time == 0 ? Self.boltRoom : 0 }
        return (marks.reduce(markGap - Self.gap) { $0 + width($1) + Self.gap }).rounded(.up)
    }

    // MARK: time

    mutating func step(_ seconds: Double) {
        time += seconds
        up.step(seconds); lookX.step(seconds); lookY.step(seconds); eyes.step(seconds); presence.step(seconds); bolt.step(seconds)
        sink.step(seconds); sway.step(seconds); leap.step(seconds)
        for block in Self.order {
            marks[block]!.step(seconds)
            slots[block]!.step(seconds)
        }
        tidy()
        let due = later.filter { $0.at <= time }
        later.removeAll { $0.at <= time }
        due.forEach { perform($0.what) }
        flights.removeAll { time - $0.start >= Self.flight }
    }

    private mutating func after(_ seconds: Double, _ what: Later, _ kind: Kind = .mood) { later.append((time + seconds, what, kind)) }
    private mutating func drop(_ kind: Kind) { later.removeAll { $0.kind == kind } }
    private mutating func go(_ motion: WritableKeyPath<Stage, Motion>, _ keys: Motion.Key...) { self[keyPath: motion].go(keys, still: isStill) }
    private mutating func goMark(_ block: Block, _ keys: Motion.Key...) { marks[block]!.go(keys, still: isStill) }
    private func hop(_ value: Double) -> Motion.Key { isNight ? .init(Motion.slowTime, value, .slow) : .init(Motion.hopTime, value, .hop) }

    private mutating func perform(_ what: Later) {
        switch what {
        case .calm: calm()
        case .blink: blink()
        case .uncover(let isLast): uncover(isLast: isLast)
        case .land: land()
        case .doze: if troubles.isEmpty { go(\.eyes, .init(0.3, 0)) }
        case .arrive: arrive()
        case .show(let block): show(block)
        case .forgive:
            pokes = []
            calm()
        case .soothe:
            calm()
            if !isNight { blink() }
        }
    }

    // MARK: the few things it can do

    private mutating func blink(_ times: Int = 1) {
        var keys: [Motion.Key] = []
        for _ in 0..<times { keys += [.init(0.06, 0.05, .in), .init(0.09, 1, .out), .init(0.07, 1)] }
        eyes.go(keys, still: isStill)
    }

    private mutating func look(_ x: Double, _ y: Double, _ duration: Double = 0.12) {
        go(\.lookX, .init(duration, x, .out))
        go(\.lookY, .init(duration, y, .out))
    }

    private mutating func look(at block: Block) {
        let window = place.windows[block] ?? place.seat, x = window.x - place.seat.x, y = window.y - place.seat.y, far = max(1, hypot(x, y))
        look(x / far, y / far)
    }

    /// Each mark to its place: the last one next to the time.
    private mutating func settleMarks() {
        var slot = 0.0
        for block in held.reversed() {
            if marks[block]!.value == 0 { slots[block]!.set(slot) } else if slots[block]!.goal != slot { slots[block]!.go([hop(slot)], still: isStill) }
            slot += width(block) + Self.gap
        }
    }
    /// What has gone back behind it leaves its place to the others.
    private mutating func tidy() {
        let gone = held.filter { !troubles.contains($0) && marks[$0]!.value == 0 && !marks[$0]!.isMoving }
        guard !gone.isEmpty else { return }
        held.removeAll(where: gone.contains)
        settleMarks()
    }
    /// From behind it over the time to its place.
    private mutating func toss(_ block: Block) {
        held = Self.order.filter { $0 == block || held.contains($0) }
        settleMarks()
        goMark(block, isNight ? .init(Motion.slowTime, 1, .slow) : .init(0.36, 1))
    }
    private mutating func bounce() { if !isNight { go(\.up, .init(0.1, 2, .out), .init(0.1, 0, .in)) } }

    /// How it is when nothing happens: in the bar it looks ahead, or at the marks when there are
    /// any; in the panel at the first window that wants a look.
    private mutating func calm() {
        go(\.sink, isDucked ? .init(0.14, 1, .in) : hop(0))
        go(\.sway, .init(0.2, 0))
        go(\.up, .init(0.12, 0))
        if spot == .bar {
            look(troubles.isEmpty ? 0 : -1, 0)
            go(\.eyes, .init(0.12, !troubles.isEmpty || !isNight || isHovered ? 1 : 0))
            if isHovered { look(0, 0.15) }
            return
        }
        if let first = Self.order.first(where: troubles.contains) { look(at: first) } else { look(0, 0) }
        go(\.eyes, .init(0.12, 1))
    }

    // MARK: things that happen

    /// Something wants a look, or no longer does.
    mutating func trouble(_ block: Block, _ isOn: Bool) {
        guard isOn != troubles.contains(block) else { return }
        troubles = Self.order.filter { $0 == block ? isOn : troubles.contains($0) }
        // On its way: it is shown when it gets there.
        guard !isLeaping else { return }
        drop(.mood)
        guard spot == .bar else {
            calm()
            if isOn {
                look(at: block)
                go(\.up, .init(0.11, 6, .out), .init(0.12, 0, .in))
                go(\.eyes, .init(0.12, 1))
            } else {
                blink()
                after(0.22, .calm)
            }
            return
        }
        for other in troubles where other != block && marks[other]!.goal < 1 { toss(other) }
        isOn ? cover(block) : lose(block)
    }

    /// With a little hop it tosses a mark over the time and looks after it.
    private mutating func cover(_ block: Block) {
        go(\.bolt, .init(0.1, 0))
        toss(block)
        go(\.sink, .init(0.1, 0))
        bounce()
        go(\.eyes, .init(0.08, 1))
        go(\.lookX, .init(0.12, -0.7, .out), .init(0.24, -1))
        go(\.lookY, .init(0.12, -0.7, .out), .init(0.24, 0))
        if !isStill { after(isNight ? 0.5 : 0.36, .blink) }
    }

    /// The mark comes back the way it went.
    private mutating func lose(_ block: Block) {
        goMark(block, .init(0.3, 0))
        go(\.lookX, .init(0.15, -0.7), .init(0.15, troubles.isEmpty ? 0 : -1))
        go(\.lookY, .init(0.15, -0.7), .init(0.15, 0))
        tidy()
        after(isStill ? 0 : 0.26, .uncover(isLast: troubles.isEmpty))
    }

    private mutating func uncover(isLast: Bool) {
        bounce()
        guard isLast else { return blink() }
        go(\.bolt, .init(0.15, 0), .init(0.2, isPlugged ? 1 : 0, .out))
        if isNight, !isHovered { go(\.eyes, .init(0.4, 1), .init(0.3, 0)) } else { blink(2) }
    }

    mutating func plug(_ isOn: Bool) {
        guard isOn != isPlugged else { return }
        isPlugged = isOn
        if spot == .bar, held.isEmpty, !isLeaping {
            go(\.bolt, hop(isOn ? 1 : 0))
            guard !isNight else { return }
            let side = isOn ? -1.0 : 0
            go(\.lookX, .init(0.12, side, .out), .init(0.3, side), .init(0.14, 0))
            after(0.5, .blink)
        } else if !isOn {
            go(\.bolt, .init(0.1, 0))
        }
    }

    /// Which mark the battery has changes its width a little.
    mutating func shortOfPower(_ isShort: Bool) {
        guard isShort != isShortOfPower else { return }
        isShortOfPower = isShort
        if spot == .bar { settleMarks() }
    }

    /// Faded while nothing has been read.
    mutating func know(_ isKnown: Bool) {
        guard isKnown != self.isKnown else { return }
        self.isKnown = isKnown
        go(\.presence, .init(0.2, isKnown ? 1 : 0.5))
    }

    mutating func turn(night: Bool) {
        guard night != isNight else { return }
        isNight = night
        if !isLeaping, spot == .bar || !isOpen { calm() }
    }

    // MARK: the pointer

    /// On or off its place in the menu bar.
    mutating func hover(_ isOn: Bool) {
        guard isOn != isHovered else { return }
        isHovered = isOn
        guard spot == .bar, !isLeaping else { return }
        guard isOn else { return calm() }
        look(0, 0.15)
        go(\.up, .init(0.1, 2, .out), .init(0.11, 0, .in))
        if isNight, held.isEmpty { go(\.eyes, .init(0.14, 1, .out)) } else { blink() }
    }

    /// Where it would look with the pointer at `point`, 1 being as far as its eyes go; nil when it
    /// does not mind the pointer, or already looks about there.
    func glance(at point: CGPoint) -> CGPoint? {
        guard spot == .panel, !isStill, !isNight, !isDucked, later.isEmpty else { return nil }
        let face = face, x = point.x - face.x, y = point.y - face.y, far = hypot(x, y), share = min(1, far / 40) / max(1, far)
        let there = CGPoint(x: x * share, y: y * share)
        return hypot(there.x - lookX.goal, there.y - lookY.goal) < 0.15 ? nil : there
    }

    /// The pointer goes over the panel: it looks there.
    mutating func watch(_ point: CGPoint) {
        if let there = glance(at: point) { look(there.x, there.y, 0.1) }
    }

    /// The pointer has left the panel.
    mutating func unwatch() {
        if spot == .panel, later.isEmpty { calm() }
    }

    /// Poked, `side` -1 to 1 from the left: a little hop and a look there. Three in a row are too much:
    /// it ducks, after a while only its eyes come out and look elsewhere, and then it is back.
    mutating func poke(_ side: Double) {
        guard spot == .panel, !isDucked else { return }
        drop(.mood)
        pokes = pokes.filter { time - $0 < 1.6 } + [time]
        let isFedUp = pokes.count >= 3
        guard !isStill else {
            eyes.set(isFedUp ? 1 : 0)
            if isFedUp { sink.set(0.3) }
            return after(isFedUp ? 1.2 : 0.3, isFedUp ? .forgive : .calm)
        }
        guard isFedUp else {
            go(\.up, .init(0.11, 10, .out), .init(0.12, 0, .in), .init(0.07, 2, .out), .init(0.07, 0, .in))
            go(\.eyes, .init(0.05, 0.05, .in), .init(0.1, 1, .out))
            look(side, 0.2, 0.1)
            return after(0.75, .calm)
        }
        look(0, 0)
        go(\.up, .init(0.05, 0))
        go(\.eyes, .init(0.08, 1))
        go(\.sink, .init(0.14, 1, .in), .init(0.55, 1), .init(0.22, 0.34, .out), .init(0.75, 0.34))
        go(\.lookX, .init(0.6, 0), .init(0.3, 0), .init(0.12, -1), .init(0.45, -1), .init(0.12, 0.6))
        after(1.7, .forgive)
    }

    /// Stroked to and fro, `side` the way the hand goes: it shuts its eyes and sways along.
    mutating func pet(_ side: Double) {
        guard spot == .panel, !isDucked else { return }
        drop(.mood)
        go(\.eyes, .init(0.08, 0))
        look(0, 0)
        go(\.sway, .init(0.16, min(1, max(-1, side)) * 3, .out))
        after(0.6, .soothe)
    }

    // MARK: to the panel and back

    /// From where it is now in one arc, its size along with it. Changing its mind on the way starts
    /// another hop from there.
    private mutating func hop(to spot: Spot) {
        origin = face
        (self.spot, target) = (.between, spot)
        leap.set(0)
        go(\.leap, hop(1))
        go(\.up, .init(0.05, 0))
        go(\.sink, .init(0.05, 0))
        go(\.sway, .init(0.05, 0))
        after(isNight ? 0.5 : 0.3, spot == .panel ? .land : .arrive, .hop)
    }

    /// The panel opens: it hops down and the marks fly each to its window.
    mutating func comeDown() {
        guard !isOpen else { return }
        drop(.mood)
        drop(.hop)
        isOpen = true
        isDucked = false
        let shown = marksNow
        held = []
        go(\.bolt, .init(0.08, 0))
        for block in Self.order { marks[block]!.set(0) }
        if !isStill { flights += shown.enumerated().map { Flight(block: $1.block, start: time + Double($0) * 0.04, x: $1.x, y: $1.y, scale: $1.scale) } }
        if spot == .panel { return calm() }
        guard !isStill else {
            spot = .panel
            return calm()
        }
        go(\.eyes, .init(0.08, 1))
        look(0.75, 0.65, 0.08)
        hop(to: .panel)
    }

    private mutating func land() {
        spot = .panel
        calm()
        if isNight { after(0.9, .doze) } else if troubles.isEmpty { after(0.2, .blink) }
    }

    /// The panel closes: it hops back up and then the marks come out again.
    mutating func goUp() {
        guard isOpen else { return }
        drop(.mood)
        drop(.hop)
        (isOpen, isHovered, isDucked) = (false, false, false)
        if spot == .bar { return arrive() }
        guard !isStill else {
            spot = .bar
            held = troubles
            for block in troubles { marks[block]!.set(1) }
            bolt.set(troubles.isEmpty && isPlugged ? 1 : 0)
            settleMarks()
            return calm()
        }
        look(-0.75, -0.65, 0.08)
        go(\.eyes, .init(0.08, 1))
        hop(to: .bar)
    }

    private mutating func arrive() {
        spot = .bar
        held = []
        guard !troubles.isEmpty else {
            go(\.bolt, .init(0.3, isPlugged ? 1 : 0, .out))
            guard isNight, !isHovered else { return calm() }
            look(0, 0)
            return go(\.eyes, .init(0.2, 1), .init(0.25, 0))
        }
        for (i, block) in troubles.enumerated() { after(Double(i) * 0.07, .show(block)) }
    }

    private mutating func show(_ block: Block) {
        toss(block)
        look(-1, 0, 0.36)
        go(\.eyes, .init(0.1, 1))
    }

    /// A list opens where it sits, or goes again.
    mutating func duck(_ isOn: Bool) {
        guard isOn != isDucked else { return }
        isDucked = isOn
        guard spot == .panel else { return }
        drop(.mood)
        go(\.up, .init(0.05, 0))
        go(\.sway, .init(0.05, 0))
        go(\.sink, isOn ? .init(0.14, 1, .in) : hop(0))
        if !isOn { calm() }
    }

    // MARK: what is seen

    struct Face: Equatable, Sendable {
        var x: CGFloat = 0, y: CGFloat = 0, size: CGFloat = Stage.small
        /// How far the eyes are from their place, of its size.
        var lookX: CGFloat = 0, lookY: CGFloat = 0
        /// How open the eyes are.
        var eyes: CGFloat = 1
        var opacity: CGFloat = 1
    }

    struct ShownMark: Equatable, Sendable {
        let block: Block
        var x, y, scale, opacity: CGFloat
    }

    struct Frame: Equatable, Sendable {
        var spot: Spot
        var face: Face
        /// In the menu bar.
        var marks: [ShownMark]
        /// The bolt's middle, and how much it is there.
        var bolt: CGPoint?
        var boltOpacity: CGFloat
        /// On their way to their windows.
        var flying: [ShownMark]
    }

    private var face: Face {
        let bar = Face(x: place.right - Self.small / 2, y: place.middle, size: Self.small)
        // All the way down it is out of sight.
        let seated = Face(x: place.seat.x + sway.value, y: place.seat.y + sink.value * (Self.large * 0.5 + place.ledge - place.seat.y + 0.5), size: Self.large)
        var face = spot == .bar ? bar : seated
        if spot == .between {
            let end = target == .panel ? seated : bar, s = leap.value
            func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * s }
            face = Face(x: between(origin.x, end.x), y: between(origin.y, end.y) - Self.arc * sin(.pi * min(1, max(0, s))), size: between(origin.size, end.size))
        }
        // Never past the top of the screen.
        face.y = max(face.y - up.value, face.size / 2)
        (face.lookX, face.lookY, face.eyes, face.opacity) = (lookX.value * Self.reach(face.size), lookY.value * Self.reach(face.size), eyes.value, presence.value)
        return face
    }

    private var marksNow: [ShownMark] {
        let face = face, end = place.right - Self.small - place.time - markGap
        return held.map { block in
            let out = min(1, max(0, marks[block]!.value)), there = end - slots[block]!.value - width(block) / 2
            // Up at once, level over the digits, and down at the end, small until it lands.
            let height = min(Self.toss, abs(there - face.x) * 0.2) * (1 - pow(2 * out - 1, 4)), landed = Motion.Curve.inOut.at(max(0, (out - 0.7) / 0.3))
            return ShownMark(block: block, x: face.x + (there - face.x) * out, y: place.middle - 0.3 - height, scale: Mark.scale * (0.5 + 0.5 * landed), opacity: min(1, out * 8))
        }
    }

    var frame: Frame {
        let face = face, out = bolt.value, showsBolt = out > 0.01 && spot == .bar
        let flying = flights.map { flight -> ShownMark in
            let t = min(1, max(0, (time - flight.start) / Self.flight)), u = Motion.Curve.inOut.at(t), window = place.windows[flight.block] ?? place.seat
            return ShownMark(block: flight.block, x: flight.x + (window.x - flight.x) * u, y: flight.y + (window.y - flight.y) * u * u,
                             scale: flight.scale + (1.5 - flight.scale) * sin(.pi * t * 0.8), opacity: t > 0.75 ? (1 - t) * 4 : 1)
        }
        return Frame(spot: spot, face: face, marks: spot == .bar ? marksNow : [],
                     bolt: showsBolt ? CGPoint(x: face.x - Self.small / 2 + 5 - (Self.boltWidth + 0.8) * out, y: place.middle) : nil,
                     boltOpacity: min(1, max(0, out * 3)), flying: flying)
    }

    // MARK: ahead of time

    static let framesPerSecond = 60.0

    /// Everything from now until it is still, a frame at a time, and how it is then.
    func ahead() -> (frames: [Frame], end: Stage) {
        var stage = self, frames = [frame]
        while stage.isMoving, frames.count < 600 {
            stage.run(1 / Self.framesPerSecond)
            frames.append(stage.frame)
        }
        return (frames, stage)
    }

    /// Goes on by so many seconds in steps small enough for what is due on the way.
    mutating func run(_ seconds: Double) {
        guard isMoving else { return time += seconds }
        let steps = max(1, (seconds * 2 * Self.framesPerSecond).rounded(.up))
        for _ in 0..<min(1200, Int(steps)) { step(seconds / steps) }
    }
}
