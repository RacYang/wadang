import CoreGraphics
import Foundation

/// The little one is this Mac, and what it does says how the Mac is. Its breath goes with the load, how
/// full it is with the battery and the quota, its eyes and head with the network; the three lie over each
/// other and change without steps (`Vigor`, `Breath`). A mark beside it says why: never by itself while
/// all is well, when asked in the menu bar's own ink, and when something is wrong unasked and in red.
///
/// All of it is worked out here, without drawing: `step` moves time on, `frame` says where everything
/// is. A value, so what will happen can be played out ahead on a copy. Lengths are in points, y down
/// from the top of the screen.
nonisolated struct Stage: Sendable {
    // MARK: places

    /// Where things are on the screen.
    struct Place: Equatable, Sendable {
        /// In the menu bar, its right end and the middle of the bar. It never leaves this place there.
        var right: CGFloat = 0
        var middle: CGFloat = 12
        /// With the clock off there is nowhere to say things when asked.
        var hasClock = true
        /// In the panel, where its middle is, and the edge it looks over: nothing of it shows below.
        var seat = CGPoint.zero
        var ledge: CGFloat = 0
        /// Beside a list's title.
        var listSeat = CGPoint.zero
        /// The middle of each window.
        var windows: [Block: CGPoint] = [:]
    }

    /// Its size in the menu bar, in the panel and beside a list's title.
    static let small: CGFloat = 20, large: CGFloat = 42, listed: CGFloat = 25
    /// The room for a mark, left of it. It is there whether there is one or not.
    static let markRoom: CGFloat = 15
    /// What is said first.
    static let order: [Block] = [.network, .load, .battery, .quota]
    /// How high a hop between places goes.
    private static let arc: CGFloat = 12
    /// The strength it takes to hop rather than climb.
    private static let tired = 0.5

    enum Spot: Sendable { case bar, panel, list, between }
    /// What a list is about. The one of zones leaves it no room, so it goes out of sight.
    enum List: Equatable, Sendable { case block(Block), zones }
    enum Eyes: CaseIterable, Sendable {
        case open, smiling, content, shut, weary, strained
        /// Both are the same two lines.
        var isShut: Bool { self == .content || self == .shut }
    }

    // MARK: state

    /// No motion at all: everything is at once where it would come to.
    var isStill = false
    /// In Low Power Mode it only blinks.
    var isQuiet = false
    var place = Place()
    private(set) var mac = MacState()
    /// What wants a look, the most urgent first.
    private(set) var troubles: [Block] = []
    private(set) var isKnown = true
    private(set) var isOpen = false
    private(set) var spot = Spot.bar
    private(set) var isHovered = false
    /// The window the pointer is on.
    private(set) var asked: Block?
    private(set) var list: List?

    private var time = 0.0
    private var dice: Dice
    private(set) var vigor = Vigor()
    private var breath = Breath()
    private var isDownloading = false
    /// The trouble has been looked at: it goes easier from then on.
    private var isSeen = false
    private var lostSince = 0.0

    /// Added to its place and size; `calm` is how much of its breath shows.
    private var up = Motion(0), sway = Motion(0), turn = Motion(0), swell = Motion(0), calm = Motion(1), away = Motion(0)
    private var lids = Motion(1), presence = Motion(1), leap = Motion(0), nudge = Motion(0)
    /// Where it looks of its own accord, over where its body does; `mind` is how much.
    private var lookX = Motion(0), lookY = Motion(0), mind = Motion(0)

    private struct Gaze: Equatable { var x = 0.0, y = 0.0, turn = 0.0 }
    private var gaze = Gaze()
    /// At work its eyes go over what it does, a step at a time.
    private var scan = 0.0, scanned = 0.0, work = 0.0
    /// What is in `gaze` of its eyes following a download.
    private var fall = 0.0

    private var eyes = Eyes.open, eyesBefore: Eyes?, eyesShare = 1.0
    private var passing: (eyes: Eyes, until: Double)?

    /// A hop's start and its end.
    private var origin = (x: CGFloat(0), floor: CGFloat(0), size: Stage.small), target = Spot.bar

    private struct Said: Sendable {
        let mark: Mark, isHot: Bool, block: Block?
        var out = Motion(0)
        var presence = Motion(1)
        /// When it swallows it, and when it just goes.
        var eatenAt, goneAt: Double?
        /// The bolt of a charger that comes or goes: nothing it says.
        var isAside = false
        var isGoing = false, fades = false
        var isOver: Bool { isGoing && (fades ? presence.value <= 0 : out.value <= 0 && !out.isMoving) }
    }
    private var said: [Said] = []
    /// The one it says now; the others are on their way out.
    private var saying: Int? { said.lastIndex { !$0.isGoing && !$0.isAside } }

    private struct Flight: Sendable { let mark: Mark, block: Block, start: Double, x, y: CGFloat }
    private static let flight = 0.3
    private var flights: [Flight] = []

    /// Something to do later. Anything new drops the `.act`s, the pointer and a new trouble the `.turn`s.
    private enum Kind: Sendable { case act, turn, hop }
    private var later: [(at: Double, kind: Kind, what: @Sendable (inout Stage) -> Void)] = []
    private enum Habit: Sendable { case blink, wander, rest, mind }
    private var habits: [Habit: Double] = [:]

    init(seed: Int32 = 7) { dice = Dice(seed: seed) }

    private var isTired: Bool { vigor.weakness > Self.tired }
    private var hopKey: (Double, Motion.Curve) { isTired ? (Motion.slowTime, .slow) : (Motion.hopTime, .hop) }

    /// Whatever it was doing is done; it still breathes and blinks.
    var isSettled: Bool {
        later.isEmpty && flights.isEmpty && eyesShare >= 1 && time >= (passing?.until ?? 0)
            && !said.contains { $0.out.isMoving || $0.presence.isMoving || $0.isGoing || $0.eatenAt != nil || $0.goneAt != nil }
            && ![up, sway, turn, swell, calm, away, lids, presence, leap, nudge, lookX, lookY, mind].contains(where: \.isMoving)
    }
    /// Nothing will change until something happens.
    var isAtRest: Bool {
        guard isStill || !isKnown, isSettled else { return false }
        // Standing still it takes on what it was just told in its next step.
        var next = self
        next.step(0)
        return next.frame == frame && next.isSettled
    }

    // MARK: the few things it can do

    private mutating func go(_ motion: WritableKeyPath<Stage, Motion>, _ keys: Motion.Key...) { self[keyPath: motion].go(keys, still: isStill) }
    private mutating func after(_ seconds: Double, _ kind: Kind = .act, _ what: @escaping @Sendable (inout Stage) -> Void) { later.append((time + seconds, kind, what)) }
    private mutating func drop(_ kinds: Kind...) { later.removeAll { kinds.contains($0.kind) } }

    private mutating func blink(_ times: Int = 1) {
        guard !isStill else { return }
        let pace = isTired ? 2.6 : 1
        lids.go((0..<times).flatMap { _ in [Motion.Key(0.06 * pace, 0.05, .in), .init(0.09 * pace, 1, .out), .init(0.07, 1)] })
    }
    /// Looks there over what its body does; without `hold` until told otherwise.
    private mutating func look(_ x: Double, _ y: Double, hold: Double? = nil, in duration: Double = 0.1) {
        go(\.lookX, .init(duration, x, .out))
        go(\.lookY, .init(duration, y, .out))
        if let hold { go(\.mind, .init(0.08, 1), .init(hold, 1), .init(0.22, 0)) } else { go(\.mind, .init(0.08, 1)) }
    }
    private mutating func look(at block: Block, hold: Double) {
        let there = direction(of: block)
        look(there.x, there.y, hold: hold)
    }
    private mutating func lookAtMark(hold: Double? = nil) { look(-0.1, 0.01, hold: hold) }
    private mutating func rest() { go(\.mind, .init(0.22, 0)) }
    private mutating func make(_ eyes: Eyes, for seconds: Double) { passing = (eyes, time + seconds) }
    /// From its seat in the panel to a window.
    private func direction(of block: Block) -> (x: Double, y: Double) {
        let window = place.windows[block] ?? place.seat, x = window.x - place.seat.x, y = window.y - place.seat.y, far = max(1, hypot(x, y))
        return (x / far * 0.075, y / far * 0.085)
    }

    // MARK: the body

    private mutating func feel(_ seconds: Double) {
        let goal = goal
        if isStill { vigor = goal } else { vigor.follow(goal, for: seconds) }
        breath.step(isStill ? 0 : seconds, vigor, isSeen: isSeen)
    }
    /// Once it counts as a download it has to go well down again.
    private mutating func followDownload() {
        isDownloading = !troubles.contains(.network) && (mac.download ?? 0) >= (isDownloading ? Vigor.downloadEnds : Vigor.downloadStarts)
    }
    private var goal: Vigor {
        var about = Set(Block.allCases)
        if let asked { about = [asked] } else if let list { if case .block(let block) = list { about = [block] } else { about = [] } }
        return Vigor(of: mac, troubles: troubles, about: about, isDownloading: isDownloading)
    }

    /// Where its body looks by itself: at what it works on, after what comes in, or about for a way out.
    private mutating func follow(_ seconds: Double) {
        let holds = isStill || isQuiet
        func share(_ value: Double) -> Double { min(1, max(0, value)) }
        func between(_ a: Double, _ b: Double, _ share: Double) -> Double { a + (b - a) * share }
        let smooth = Motion.Curve.inOut
        var goal = Gaze(x: 0, y: 0.035 * vigor.weakness, turn: -3 * vigor.weakness)
        work = share((vigor.effort - 0.08) / 0.3) * (1 - vigor.download) * (1 - vigor.strain) * (1 - vigor.lost)
        if work > 0.01 {
            scanned += seconds / between(0.66, 0.25, vigor.effort)
            scan = work * [-0.055, -0.018, 0.018, 0.055][holds ? 1 : Int(scanned) % 4]
            goal.y += 0.1 * work
        } else {
            scan = 0
            if vigor.strain > 0.5 { goal.y += 0.03 }
        }
        var falling = 0.0
        if vigor.download > 0.01 {
            let part = (time / between(1.35, 0.7, share((vigor.effort - 0.16) / 0.4))).truncatingRemainder(dividingBy: 1)
            let fall = part < 0.5 ? between(-0.075, 0.09, smooth.at(part / 0.5)) : part < 0.72 ? 0.09 : between(0.09, -0.075, smooth.at(min(1, (part - 0.72) / 0.12)))
            falling = vigor.download * (holds ? 0.05 : fall)
            goal.y += falling
        }
        if vigor.lost > 0.01 {
            let pace = isSeen || time - lostSince > 10 ? 2.6 : 1.5, turns = time / pace, side = Int(turns) % 2 == 1 ? 1.0 : -1
            let way = holds ? 1 : side * (2 * smooth.at(min(1, turns.truncatingRemainder(dividingBy: 1) * pace / 0.18)) - 1)
            goal.x += vigor.lost * way * 0.072
            goal.y -= vigor.lost * 0.06
            goal.turn += vigor.lost * way * 10
        }
        if spot == .panel, asked == nil, let first = troubles.first, vigor.lost < 0.01 {
            let there = direction(of: first)
            goal.x += there.x * 0.5
            goal.y += there.y * 0.5
        }
        if spot == .list { (goal.x, goal.y) = (goal.x - 0.05, goal.y + 0.055) }
        let near = isStill ? 1 : 1 - exp(-seconds / 0.05)
        fall += (falling - fall) * near
        gaze = Gaze(x: gaze.x + (goal.x - gaze.x) * near, y: gaze.y + (goal.y - gaze.y) * near, turn: gaze.turn + (goal.turn - gaze.turn) * near)
    }

    private var mood: Eyes {
        if !isKnown { return .shut }
        if let passing, time < passing.until { return passing.eyes }
        if vigor.strain > 0.5 { return .strained }
        return vigor.weakness > 0.62 && mind.value < 0.3 ? .weary : .open
    }

    // MARK: time

    mutating func step(_ seconds: Double) {
        time += seconds
        up.step(seconds); sway.step(seconds); turn.step(seconds); swell.step(seconds); calm.step(seconds); away.step(seconds)
        lids.step(seconds); presence.step(seconds); leap.step(seconds); nudge.step(seconds)
        lookX.step(seconds); lookY.step(seconds); mind.step(seconds)
        stepMarks(seconds)
        if later.contains(where: { $0.at <= time }) {
            let due = later.filter { $0.at <= time }
            later.removeAll { $0.at <= time }
            due.forEach { $0.what(&self) }
        }
        flights.removeAll { time - $0.start >= Self.flight }
        followDownload()
        if isKnown {
            feel(seconds)
            live()
        }
        follow(seconds)
        let mood = mood
        if mood != eyes { (eyesBefore, eyes, eyesShare) = (eyes, mood, 0) }
        eyesShare = min(1, eyesShare + seconds / 0.1)
    }

    private mutating func stepMarks(_ seconds: Double) {
        guard !said.isEmpty else { return }
        for i in said.indices {
            said[i].out.step(seconds)
            said[i].presence.step(seconds)
            if let at = said[i].eatenAt, time >= at {
                (said[i].eatenAt, said[i].isGoing) = (nil, true)
                said[i].out.go([.init(0.2, 0, .in)])
            }
            if let at = said[i].goneAt, time >= at {
                (said[i].goneAt, said[i].isGoing, said[i].fades) = (nil, true, true)
                said[i].presence.go([.init(0.2, 0)])
            }
        }
        said.removeAll(where: \.isOver)
    }

    /// Goes on by so many seconds in steps small enough for what is due on the way.
    mutating func run(_ seconds: Double) {
        guard seconds > 0 else { return }
        guard !isAtRest else { return time += seconds }
        let steps = max(1, (seconds * Self.stepsPerSecond - 1e-6).rounded(.up))
        for _ in 0..<Int(steps) { step(seconds / steps) }
    }
    static let stepsPerSecond = 60.0

    /// Awake and at its post while all is well: it blinks, now and then looks elsewhere, and once in a
    /// while shuts its eyes for a moment because it can. In trouble it glances at what it is about.
    private mutating func live() {
        guard !isStill, spot != .between else { return }
        if !lids.isMoving, mood == .open, isDue(.blink, { $0.untilBlink() }) { blink(dice.roll() < 0.14 ? 2 : 1) }
        guard !isQuiet, later.isEmpty, mind.value < 0.02, !mind.isMoving, !isHovered, asked == nil, list == nil else { return }
        if vigor.effort < 0.12, vigor.strain < 0.01, vigor.weakness < 0.3, vigor.lost < 0.1 {
            if isDue(.wander, { $0.between(4, 9) }) {
                let side: Double = dice.roll() < 0.5 ? -1 : 1
                look(side * dice.between(0.06, 0.085), dice.between(-0.045, 0.03), hold: dice.between(0.7, 1.7))
                go(\.turn, .init(0.16, side * 3, .out), .init(1, side * 3), .init(0.25, 0))
            } else if isDue(.rest, { $0.between(16, 28) }) {
                make(.content, for: 2.1)
            }
        } else if let first = troubles.first, vigor.strain < 0.01, isDue(.mind, { $0.between(6, 11) }) {
            spot == .bar ? lookAtMark(hold: 0.6) : look(at: first, hold: 0.8)
        }
    }
    private mutating func isDue(_ habit: Habit, _ gap: (inout Dice) -> Double) -> Bool {
        if habits[habit] == nil {
            let first = gap(&dice)
            habits[habit] = time + first * dice.roll()
        }
        guard time >= habits[habit]! else { return false }
        habits[habit] = time + gap(&dice)
        return true
    }

    // MARK: marks

    private func mark(of block: Block) -> Mark {
        switch block {
        case .network: .network
        case .load: .load
        case .battery: mac.isShortOfPower ? .shortPower : .battery
        case .quota: .quota
        }
    }
    /// Takes it out from behind itself to its left, and puts away what was there.
    private mutating func say(_ mark: Mark?, isHot: Bool = false, about block: Block? = nil) {
        var isFirst = true
        if let i = saying {
            if said[i].mark == mark, said[i].isHot == isHot { return }
            isFirst = false
            said[i].isGoing = true
            said[i].out.go([.init(0.16, 0, .in)], still: isStill)
            if isStill { said.remove(at: i) }
        }
        guard let mark else { return }
        var new = Said(mark: mark, isHot: isHot, block: block)
        let (duration, curve) = hopKey
        new.out.go([.init(isFirst ? 0 : 0.12, 0), .init(duration, 1, curve)], still: isStill)
        said.append(new)
    }
    private mutating func say(_ block: Block) { say(mark(of: block), isHot: true, about: block) }
    /// How it stands while nobody asks: with the most urgent trouble, or with nothing.
    private mutating func saySame() { if let first = troubles.first { say(first) } else { say(nil) } }

    // MARK: things that happen

    /// New readings. What is wrong comes by `trouble`, once it counts.
    mutating func read(_ mac: MacState) {
        let before = self.mac
        self.mac = mac
        if mac.isPlugged != before.isPlugged, mac.charge != nil, before.charge != nil { plug(mac.isPlugged) }
        // The battery's mark depends on which of its troubles it is.
        if mac.isShortOfPower != before.isShortOfPower, let saying, said[saying].block == .battery { say(.battery) }
    }

    /// Whether these readings would show on it no sooner than with its next breath.
    func isLike(_ mac: MacState) -> Bool {
        var next = self
        next.mac = mac
        next.followDownload()
        return vigor.isClose(to: next.goal) && goal.isClose(to: next.goal) && mac.isPlugged == self.mac.isPlugged && mac.isShortOfPower == self.mac.isShortOfPower
    }

    /// Something wants a look, or no longer does.
    mutating func trouble(_ block: Block, _ isOn: Bool) {
        guard isOn != troubles.contains(block) else { return }
        troubles = Self.order.filter { $0 == block ? isOn : troubles.contains($0) }
        if isOn, block == .network { lostSince = time }
        // On its way: it is told when it gets there.
        guard spot != .between else { return }
        guard spot == .bar else {
            if isOn {
                passing = nil
                guard !isStill else { return }
                go(\.up, .init(0.11, 4, .out), .init(0.12, 0, .in))
                look(at: block, hold: 0.9)
            } else if troubles.isEmpty {
                relax()
            }
            return
        }
        if isOn { tell(block) } else if troubles.isEmpty { relax() } else {
            saySame()
            blink()
        }
    }

    /// It stops, starts, looks at you, takes the mark out, looks at it and at you again. Only once:
    /// after that it stays as it is.
    private mutating func tell(_ block: Block) {
        drop(.act, .turn)
        passing = nil
        isSeen = false
        guard !isStill else { return saySame() }
        look(0, 0)
        go(\.lids, .init(0.06, 1))
        go(\.calm, .init(0.08, 0), .init(1.05, 0), .init(0.1, 1))
        if !isTired { go(\.up, .init(0.09, 1.6, .out), .init(0.1, 0, .in)) }
        after(0.2) {
            $0.say(block)
            $0.lookAtMark()
        }
        after(0.62) { $0.look(0, 0) }
        after(0.95) { $0.blink() }
        after(1.2) {
            $0.rest()
            $0.breath.pantAnew()
        }
        // Less urgent than what there was: told, and then that again.
        if block != troubles.first { after(2.6) { $0.saySame() } }
    }

    /// All over: the mark goes back, a long breath out, a smile.
    private mutating func relax() {
        drop(.act, .turn)
        say(nil)
        make(.content, for: 0.95)
        guard !isStill else { return }
        go(\.calm, .init(0.1, 0), .init(1.75, 0), .init(0.5, 1))
        go(\.swell, .init(0.5, 0.085), .init(0.12, 0.085), .init(0.85, -0.035), .init(0.5, 0))
        look(0, 0, hold: 1.6)
        after(0.95) { $0.make(.smiling, for: 0.95) }
        breath.startOver()
    }

    /// On the charger it sees the bolt, swallows it and fills up; off it, the bolt comes out and is gone.
    private mutating func plug(_ isOn: Bool) {
        guard spot == .bar, !troubles.contains(where: { $0 != .battery }), !isStill, isKnown else { return }
        drop(.act)
        if isOn {
            say(nil)
            var bolt = Said(mark: .bolt, isHot: false, block: nil)
            (bolt.out, bolt.presence, bolt.eatenAt, bolt.isAside) = (Motion(1), Motion(0), time + 0.42, true)
            bolt.presence.go([.init(0.12, 1)])
            said.append(bolt)
            lookAtMark(hold: 0.5)
            after(0.6) {
                $0.go(\.swell, .init(0.16, 0.09, .out), .init(0.2, 0.09), .init(0.5, 0))
                $0.go(\.calm, .init(0.05, 0), .init(0.8, 0), .init(0.3, 1))
                $0.make(.smiling, for: 1.1)
            }
            after(1.6) { $0.saySame() }
        } else {
            for i in said.indices where said[i].eatenAt != nil {
                (said[i].eatenAt, said[i].isGoing, said[i].fades) = (nil, true, true)
                said[i].presence.go([.init(0.1, 0)])
            }
            say(.bolt)
            if let i = saying { (said[i].goneAt, said[i].isAside) = (time + 0.6, true) }
            lookAtMark(hold: 0.45)
            go(\.swell, .init(0.2, -0.03), .init(0.5, 0))
            after(0.8) {
                $0.saySame()
                $0.blink()
            }
        }
    }

    /// Faded with its eyes shut while nothing has been read; with the first reading it opens them and
    /// takes a deep breath.
    mutating func know(_ isKnown: Bool) {
        guard isKnown != self.isKnown else { return }
        self.isKnown = isKnown
        go(\.presence, .init(0.25, isKnown ? 1 : 0.5))
        guard isKnown else {
            (vigor, breath) = (Vigor(), Breath())
            return
        }
        guard !isStill else { return }
        go(\.calm, .init(0.05, 0), .init(1.1, 0), .init(0.4, 1))
        go(\.swell, .init(0.45, 0.08), .init(0.7, 0))
        breath.startOver()
        after(0.2) { $0.blink(2) }
    }

    // MARK: asked

    /// The pointer comes onto its place in the menu bar: it turns to you and says why. All well, it
    /// smiles; at work, it says at what; in trouble, one after the other.
    mutating func hover(_ isOn: Bool) {
        guard isOn != isHovered else { return }
        isHovered = isOn
        guard spot == .bar, isKnown else { return }
        drop(.act, .turn)
        guard isOn else {
            rest()
            return saySame()
        }
        look(0, 0.01)
        if vigor.lost < 0.01, !isTired, vigor.strain < 0.01 { go(\.up, .init(0.1, 1.4, .out), .init(0.11, 0, .in)) }
        guard troubles.isEmpty else {
            breath.pantAnew()
            return after(0.12, .turn) { $0.recite(0) }
        }
        guard place.hasClock else { return make(.smiling, for: 0.9) }
        if vigor.download > 0.5 || mac.isBusy {
            after(0.14) {
                $0.say($0.vigor.download > 0.5 ? .download : .load)
                $0.lookAtMark()
            }
            after(0.5) { $0.look(0, 0.01) }
        } else {
            make(.smiling, for: 0.95)
            if mac.isPlugged { after(0.1) { $0.say(.bolt) } }
        }
    }
    private mutating func recite(_ i: Int) {
        guard !troubles.isEmpty else { return }
        say(troubles[i % troubles.count])
        go(\.nudge, .init(0.1, 0.22, .out), .init(0.22, 0))
        lookAtMark()
        after(0.3) { $0.look(0, 0.01) }
        if troubles.count > 1 { after(1.25, .turn) { $0.recite(i + 1) } }
    }

    /// The pointer comes onto a window, or leaves them with nil: that one it is asked about, and its
    /// body answers for that one alone. With that one fine it nods.
    mutating func ask(_ block: Block?) {
        guard spot == .panel, block != asked else { return }
        asked = block
        drop(.act)
        passing = nil
        guard let block else { return rest() }
        guard !isStill else { return }
        look(at: block, hold: 0.5)
        guard isFine(block) else { return }
        after(0.34) {
            $0.go(\.up, .init(0.12, -2.6, .out), .init(0.14, 1, .out), .init(0.12, 0))
            $0.make(.smiling, for: 0.75)
            $0.look(0, 0.02, hold: 0.7)
        }
    }
    private func isFine(_ block: Block) -> Bool {
        guard mac.known.contains(block), !troubles.contains(block) else { return false }
        switch block {
        case .load: return !mac.isBusy
        case .network: return !isDownloading
        case .battery: return !mac.isTiring
        case .quota: return true
        }
    }

    /// Poked, `side` -1 to 1 from the left: as much strength as it has, as much it gives back.
    mutating func poke(_ side: Double) {
        guard spot == .panel || spot == .list else { return }
        drop(.act)
        passing = nil
        let size = spot == .list ? 0.55 : 1
        guard !isStill else { return make(vigor.strain > 0.5 ? .shut : .smiling, for: 0.5) }
        if vigor.lost > 0.5 {
            look(0, 0.01, hold: 0.75)
            go(\.turn, .init(0.1, -9), .init(0.16, 9), .init(0.16, -9), .init(0.16, 7), .init(0.14, 0))
        } else if vigor.strain > 0.5 {
            go(\.up, .init(0.07, -3.5 * size, .out), .init(0.12, size, .out), .init(0.12, 0))
            go(\.sway, .init(0.05, 1.4), .init(0.07, -1.4), .init(0.07, 1), .init(0.07, 0))
            breath.pantAnew()
        } else if vigor.weakness > 0.35 {
            look(side * 0.05, -0.01, hold: 0.9, in: 0.3)
            go(\.up, .init(0.35, 2.4 * size, .out), .init(0.2, 2.4 * size), .init(0.5, -1.2 * size), .init(0.3, 0))
            after(0.5) { $0.blink() }
        } else {
            let height = (10 - 6 * min(1, vigor.effort * 2.2)) * size
            go(\.up, .init(0.11, height, .out), .init(0.12, 0, .in), .init(0.07, height * 0.22, .out), .init(0.07, 0, .in))
            look(side * 0.07, 0.01, hold: 0.55)
            if vigor.effort < 0.3 { make(.smiling, for: 0.8) }
        }
    }

    // MARK: from place to place

    /// From where it is now in one arc, its size along with it. Changing its mind on the way starts
    /// another hop from there.
    private mutating func hop(to spot: Spot, _ then: @escaping @Sendable (inout Stage) -> Void) {
        origin = stand
        (self.spot, target) = (.between, spot)
        leap.set(0)
        let (duration, curve) = hopKey
        go(\.leap, .init(duration, 1, curve))
        go(\.up, .init(0.05, 0))
        drop(.hop)
        after(isTired ? 0.5 : 0.3, .hop, then)
    }

    /// The panel opens: it hops down as it is, and its mark flies to the window it is about.
    mutating func comeDown() {
        guard !isOpen else { return }
        drop(.act, .turn)
        (isOpen, isHovered) = (true, false)
        if !isStill, let saying, let block = said[saying].block {
            flights.append(Flight(mark: said[saying].mark, block: block, start: time, x: place.right - Self.small - Self.markRoom / 2, y: place.middle))
        }
        said = []
        guard !isStill else { return land() }
        look(0.06, 0.07, in: 0.08)
        hop(to: .panel) { $0.land() }
    }
    private mutating func land() {
        (spot, isSeen, passing) = (.panel, true, nil)
        breath.pantAnew()
        if let first = troubles.first { return look(at: first, hold: 0.7) }
        look(0, 0.02, hold: 0.9)
        make(.smiling, for: 0.9)
    }

    /// The panel closes: it hops back up as it is, and takes its mark out again without a word.
    mutating func goUp() {
        guard isOpen else { return }
        drop(.act, .turn)
        (isOpen, isHovered, asked, list) = (false, false, nil, nil)
        away.set(0)
        guard spot != .bar, !isStill else { return arrive() }
        look(-0.05, -0.07, in: 0.08)
        hop(to: .bar) { $0.arrive() }
    }
    private mutating func arrive() {
        drop(.hop)
        spot = .bar
        rest()
        if troubles.isEmpty { blink() } else { saySame() }
    }

    /// A list opens: it goes along, small, beside the title, and answers only for that.
    mutating func enter(_ list: List) {
        guard isOpen, self.list == nil, spot != .between || target == .panel else { return }
        drop(.act)
        (asked, self.list, passing) = (nil, list, nil)
        guard list != .zones else {
            drop(.hop)
            spot = .panel
            rest()
            return go(\.away, .init(0.14, 1, .in))
        }
        guard !isStill else { return spot = .list }
        look(0, 0.05, hold: 0.3)
        hop(to: .list) {
            $0.spot = .list
            $0.breath.pantAnew()
            $0.rest()
        }
    }
    /// Back behind its window.
    mutating func leave() {
        guard let list, isOpen else { return }
        self.list = nil
        guard list != .zones else { return go(\.away, .init(0.3, 0, .hop)) }
        guard !isStill else { return spot = .panel }
        hop(to: .panel) {
            $0.spot = .panel
            $0.rest()
        }
    }

    // MARK: what is seen

    struct Face: Equatable, Sendable {
        var x: CGFloat = 0, y: CGFloat = 0, size: CGFloat = Stage.small
        /// In degrees.
        var tilt: CGFloat = 0
        /// How far the eyes are from their place, of its size.
        var lookX: CGFloat = 0, lookY: CGFloat = 0
        var eyes = Eyes.open, eyesBefore: Eyes?
        /// How far the eyes have changed from those before.
        var eyesShare: CGFloat = 1
        /// How open the eyes are, and how far the lids hang over them.
        var openness: CGFloat = 1, lid: CGFloat = 0
        var opacity: CGFloat = 1
    }

    struct ShownMark: Equatable, Sendable {
        let mark: Mark, isHot: Bool
        var x, y, scale, opacity: CGFloat
    }

    struct Frame: Equatable, Sendable {
        var spot: Spot
        var face: Face
        /// Where it would be with no air in it: what differs only by that can be drawn at the pace of its breath.
        var breathless: Face
        /// How much of where its eyes are is their following what comes in, of its size.
        var fall: CGFloat
        /// Nothing of it shows below the edge of its window.
        var isBehind: Bool
        /// In the menu bar.
        var marks: [ShownMark]
        /// On its way to its window.
        var flying: [ShownMark]
    }

    /// Its middle, its feet and its size.
    private var stand: (x: CGFloat, floor: CGFloat, size: CGFloat) {
        func stand(at spot: Spot) -> (x: CGFloat, floor: CGFloat, size: CGFloat) {
            switch spot {
            case .bar: (place.right - Self.small / 2, place.middle + Self.small / 2, Self.small)
            case .list: (place.listSeat.x, place.listSeat.y + Self.listed / 2, Self.listed)
            case .panel, .between: (place.seat.x, place.seat.y + Self.large / 2, Self.large)
            }
        }
        guard spot == .between else { return stand(at: spot) }
        let end = stand(at: target), s = leap.value
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * s }
        return (between(origin.x, end.x), between(origin.floor, end.floor) - Self.arc * sin(.pi * min(1, max(0, s))), between(origin.size, end.size))
    }

    private func face(air: Double) -> Face {
        let stand = stand, weak = vigor.weakness
        let size = stand.size * (1 + air + swell.value + 0.015 * vigor.strain - 0.17 * weak) * (1 - away.value)
        var face = Face(x: stand.x + sway.value * (stand.size / Self.small).squareRoot(), y: stand.floor - size / 2 - up.value - away.value * 8, size: size)
        // Never past the top of the screen.
        face.y = max(face.y, size / 2 + 0.2)
        func mixed(_ own: Double, _ wanted: Double) -> Double { own + (wanted - own) * mind.value }
        face.lookX = mixed(gaze.x + scan, lookX.value)
        face.lookY = mixed(gaze.y, lookY.value) - air * 0.18
        face.tilt = gaze.turn * (1 - 0.6 * mind.value) + turn.value
        face.openness = lids.value * (1 - 0.3 * work * (1 - mind.value))
        face.lid = min(0.6, weak * 1.15)
        (face.opacity, face.eyes, face.eyesBefore, face.eyesShare) = (presence.value, eyes, eyesShare < 1 ? eyesBefore : nil, eyesShare)
        return face
    }

    var frame: Frame {
        let holds = isQuiet || isStill, air = !isKnown ? 0 : holds ? 0.06 * vigor.strain : breath.air * calm.value
        let face = face(air: air), middle = place.right - Self.small - Self.markRoom / 2
        let saying = saying
        let marks = spot != .bar ? [] : said.indices.map { i -> ShownMark in
            let word = said[i], out = word.out.value, share = min(1, max(0, out))
            return ShownMark(mark: word.mark, isHot: word.isHot, x: face.x - 1 + (middle - face.x + 1) * out, y: place.middle - sin(.pi * share) * 1.2,
                             scale: word.mark.scale * (0.55 + 0.45 * share) * (1 + (i == saying ? nudge.value : 0)), opacity: min(1, share * 5) * word.presence.value)
        }
        let flying = flights.map { flight -> ShownMark in
            let t = min(1, max(0, (time - flight.start) / Self.flight)), u = Motion.Curve.inOut.at(t), window = place.windows[flight.block] ?? place.seat, scale = flight.mark.scale
            return ShownMark(mark: flight.mark, isHot: true, x: flight.x + (window.x - flight.x) * u, y: flight.y + (window.y - flight.y) * u * u,
                             scale: scale + (1.5 - scale) * sin(.pi * t * 0.8), opacity: t > 0.75 ? (1 - t) * 4 : 1)
        }
        let isBehind = spot == .panel || spot == .between && (target == .panel || origin.size > 40 && target == .bar)
        return Frame(spot: spot, face: face, breathless: self.face(air: 0), fall: fall * (1 - mind.value), isBehind: isBehind, marks: marks, flying: flying)
    }

    /// How often its breath is drawn, in frames a second: just often enough for how fast it goes.
    var breathRate: Float {
        if vigor.strain > 0.5 { return breath.isPanting ? 24 : 8 }
        if vigor.download > 0.5 { return 13 }
        if vigor.weakness > 0.3 || vigor.lost > 0.5 { return 8 }
        return vigor.effort > 0.45 ? 12 : 9
    }
}

/// Chance, the same each time for the same seed.
nonisolated struct Dice: Sendable {
    private var state: UInt32

    init(seed: Int32) { state = UInt32(bitPattern: seed) }

    /// From 0 to 1.
    mutating func roll() -> Double {
        state = state &+ 0x6D2B_79F5
        var t = (state ^ state >> 15) &* (1 | state)
        t = (t &+ (t ^ t >> 7) &* (61 | t)) ^ t
        return Double(t ^ t >> 14) / 4_294_967_296
    }
    mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * roll() }
    /// Seconds to the next blink: mostly about 3.6, at times much longer.
    mutating func untilBlink() -> Double {
        let size = (-2 * log(1 - roll())).squareRoot()
        return min(11, max(1.4, 3.6 * exp(0.5 * size * cos(2 * .pi * roll()))))
    }
}
