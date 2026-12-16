import AppKit
import Testing
@testable import Wadang

private let place = Stage.Place(right: 1250, middle: 12, seat: CGPoint(x: 1187, y: 71.2), ledge: 79.6, listSeat: CGPoint(x: 1050, y: 90),
                                windows: [.load: CGPoint(x: 978, y: 170), .network: CGPoint(x: 1184, y: 130), .battery: CGPoint(x: 1137, y: 260), .quota: CGPoint(x: 1237, y: 260)])

private extension MacState {
    static let calm = MacState(cpu: 5, download: 0, charge: 78, known: Set(Block.allCases))
    static func busy(_ cpu: Double) -> MacState { with { $0.cpu = cpu } }
    static func with(_ change: (inout MacState) -> Void) -> MacState {
        var mac = calm
        change(&mac)
        return mac
    }
}

private func stage(_ mac: MacState = .calm, _ troubles: [Block] = [], seed: Int32 = 7, isStill: Bool = false, isQuiet: Bool = false) -> Stage {
    var stage = Stage(seed: seed)
    stage.place = place
    (stage.isStill, stage.isQuiet) = (isStill, isQuiet)
    stage.read(mac)
    troubles.forEach { stage.trouble($0, true) }
    stage.run(12)
    return stage
}

struct VigorTests {
    private func vigor(_ mac: MacState, _ troubles: [Block] = [], about: Set<Block> = Set(Block.allCases), isDownloading: Bool = false) -> Vigor {
        Vigor(of: mac, troubles: troubles, about: about, isDownloading: isDownloading)
    }

    @Test func effortGoesWithTheCPUAndALittleWithADownload() {
        #expect([0, 14, 52, 90, 100].map { vigor(.busy($0)).effort } == [0, 0, 0.5, 1, 1])
        let slow = vigor(.with { $0.download = 1 }, isDownloading: true), fast = vigor(.with { $0.download = 100 }, isDownloading: true)
        #expect(slow.effort == 0.16 && abs(fast.effort - 0.56) < 1e-9 && slow.download == 1)
        // A download is nothing to see when the CPU does far more.
        #expect(vigor(.with { ($0.cpu, $0.download) = (90, 1) }, isDownloading: true).download == 0)
    }

    @Test func weaknessIsTheWorstOfBatteryAndQuota() {
        func charge(_ percent: Double, _ troubles: [Block] = []) -> Double { vigor(.with { $0.charge = percent }, troubles).weakness }
        #expect([20, 15, 10].map { charge($0) } == [0, 0.25, 0.5] && charge(10, [.battery]) == 0.8 && charge(4, [.battery]) == 1)
        #expect(vigor(.with { ($0.charge, $0.isPlugged) = (12, true) }).weakness == 0)
        #expect(vigor(.with { ($0.charge, $0.isPlugged, $0.isShortOfPower) = (60, true, true) }, [.battery]).weakness == 0.6)
        #expect(vigor(.calm, [.quota]).weakness == 0.42 && vigor(.with { $0.quotaIsUsedUp = true }, [.quota]).weakness == 0.8)
    }

    @Test func askedAboutOneItAnswersForThatAlone() {
        let mac = MacState.with { ($0.cpu, $0.charge) = (97, 7) }, all: [Block] = [.network, .load, .battery]
        #expect(vigor(mac, all, about: [.battery]) == vigor(.with { $0.charge = 7 }, [.battery]))
        #expect(vigor(mac, all, about: [.quota]) == Vigor())
    }

    @Test func oneBreathIsAsLongAsDesigned() {
        #expect(Breath.period(Vigor()) == 5.2)
        #expect(abs(Breath.period(vigor(.busy(90))) - 1.25) < 1e-9)
        // All of it in the air of a breath: what shows is 7.5 % at rest, 10 % panting.
        func most(_ vigor: Vigor) -> Double {
            var breath = Breath()
            return (0..<600).map { _ in breath.step(1 / 60, vigor, isSeen: false); return breath.air }.max()!
        }
        #expect(abs(most(Vigor()) - 0.075) < 1e-3 && abs(most(vigor(.busy(97), [.load])) - 0.1) < 1e-3 && most(vigor(.calm, [.network])) == 0)
    }
}

struct StageTests {
    /// As long as in the design that was accepted, to a frame or two.
    @Test func everyReactionTakesAsLongAsDesigned() {
        /// In Low Power Mode, where it does nothing by itself but blink; the shortest is the one without.
        /// What ends with its eyes changing back takes the tenth of a second of that more.
        func check(_ name: String, _ expected: Double, _ mac: MacState = .calm, _ troubles: [Block] = [], before: [(inout Stage) -> Void] = [], act: (inout Stage) -> Void) {
            let times = (Int32(1)...12).map { seed -> Double in
                var stage = stage(mac, troubles, seed: seed, isQuiet: true), steps = 0
                for act in before { act(&stage); stage.run(6) }
                while !stage.isSettled { stage.run(1 / 120) }
                act(&stage)
                repeat { stage.run(1 / 120); steps += 1 } while !stage.isSettled && steps < 1200
                return Double(steps) / 120
            }
            #expect(abs(times.min()! - expected) < 0.06, "\(name): \(times.min()!), not \(expected)")
        }
        func on(_ block: Block) -> (inout Stage) -> Void { { $0.trouble(block, true) } }
        func off(_ block: Block) -> (inout Stage) -> Void { { $0.trouble(block, false) } }
        let down: (inout Stage) -> Void = { $0.comeDown() }, hot = MacState.busy(97), low = MacState.with { $0.charge = 7 }, plugged = MacState.with { $0.isPlugged = true }
        check("trouble", 1.42, hot, act: on(.load))
        check("another, more urgent", 1.42, hot, [.load], act: on(.network))
        check("another, less urgent", 3.23, hot, [.load], act: on(.quota))
        check("one over", 0.62, hot, [.load, .network], act: off(.network))
        check("all over", 2.35, .calm, [.load], act: off(.load))
        check("plugged in", 1.76) { $0.read(plugged) }
        check("unplugged", 1.02, plugged) { $0.read(.calm) }
        check("read", 1.55, before: [{ $0.know(false) }]) { $0.know(true) }
        check("pointer on", 0.95 + 0.1, plugged) { $0.hover(true) }
        check("pointer on, busy", 0.65, .busy(60)) { $0.hover(true) }
        check("pointer on, in trouble", 0.53, hot, [.load]) { $0.hover(true) }
        check("pointer off", 0.22, plugged, before: [{ $0.hover(true) }]) { $0.hover(false) }
        check("open", 1.51, act: down)
        check("open, in trouble", 1.31, hot, [.load], act: down)
        check("open, weak", 1.51, low, [.battery], act: down)
        check("close, in trouble", 0.81, hot, [.load], before: [down]) { $0.goUp() }
        check("asked, fine", 1.35, before: [down]) { $0.ask(.battery) }
        check("asked, in trouble", 0.80, hot, [.load], before: [down]) { $0.ask(.load) }
        check("to a list", 0.52, hot, [.load], before: [down]) { $0.enter(.block(.load)) }
        check("back", 0.52, hot, [.load], before: [down, { $0.enter(.block(.load)) }]) { $0.leave() }
        for (name, expected, mac, troubles) in [("", 0.85, MacState.calm, [Block]()), ("busy", 0.85, .busy(70), []), ("panting", 0.31, hot, [.load]), ("weak", 1.35, low, [.battery]), ("lost", 1.05, .calm, [.network])] {
            check("poke \(name)", expected, mac, troubles, before: [down]) { $0.poke(0.5) }
        }
    }

    /// Each state as it was drawn in the design: how large without its breath, its eyes, its mark.
    @Test func eachStateLooksAsDesigned() {
        func check(_ mac: MacState, _ troubles: [Block], size: CGFloat, _ eyes: Stage.Eyes, _ mark: Mark?) {
            let stage = stage(mac, troubles, isStill: true), frame = stage.frame
            #expect(abs(frame.breathless.size - Stage.small * size) < 0.01 && frame.face.eyes == eyes && frame.marks.map(\.mark) == (mark.map { [$0] } ?? []), "\(troubles)")
            #expect(frame.marks.allSatisfy(\.isHot) && abs(frame.face.y + frame.face.size / 2 - 22) < 1e-6)
        }
        check(.calm, [], size: 1, .open, nil)
        check(.busy(60), [], size: 1, .open, nil)
        check(.busy(97), [.load], size: 1.015, .strained, .load)
        check(.calm, [.network], size: 1, .open, .network)
        check(.with { $0.charge = 7 }, [.battery], size: 1 - 0.17 * 0.9, .weary, .battery)
        check(.with { ($0.isPlugged, $0.isShortOfPower) = (true, true) }, [.battery], size: 1 - 0.17 * 0.6, .open, .shortPower)
        check(.calm, [.quota], size: 1 - 0.17 * 0.42, .open, .quota)
        // The most urgent is what it says, its body shows them all.
        check(.with { ($0.cpu, $0.charge) = (97, 7) }, [.battery, .load], size: 1.015 - 0.17 * 0.9, .strained, .load)
        #expect(stage(.calm, [.network]).frame.face.tilt.magnitude > 5)
    }

    /// Whatever happens in the menu bar it stays where it is, its mark between it and the time, and
    /// nothing jumps.
    @Test func inTheMenuBarItKeepsItsPlaceAndItsMarkHasRoom() {
        var dice = Dice(seed: 11), stage = stage(), before = stage.frame
        let time = place.right - Stage.small - Stage.markRoom
        for _ in 0..<12_000 {
            switch dice.roll() {
            case ..<0.02: stage.trouble(Stage.order[Int(dice.roll() * 4)], dice.roll() < 0.5)
            case ..<0.025: stage.read(.with { ($0.cpu, $0.charge, $0.isPlugged) = (dice.roll() * 100, dice.roll() * 100, dice.roll() < 0.5) })
            case ..<0.035: stage.hover(dice.roll() < 0.5)
            default: break
            }
            stage.run(1 / 60)
            let frame = stage.frame
            #expect(abs(frame.face.x - (place.right - Stage.small / 2)) < 1e-6 && frame.face.y - frame.face.size / 2 >= 0.2 - 1e-6 && frame.face.size < 24)
            #expect(abs(frame.face.size - before.face.size) < 0.9 && abs(frame.face.y - before.face.y) < 1.2)
            for mark in frame.marks { #expect(mark.x - mark.mark.path.boundingBox.width * mark.scale / 2 > time + 0.5) }
            for mark in frame.marks where !before.marks.contains(where: { $0.mark == mark.mark && $0.isHot == mark.isHot }) { #expect(mark.opacity < 0.95) }
            before = frame
        }
        for mark in Mark.allCases {
            let half = mark.path.boundingBox.width * mark.scale / 2
            #expect(Stage.markRoom / 2 - half > 1.4, "\(mark)")
        }
    }

    @Test func thereIsOneOfItAndItsMarkFliesToItsWindow() {
        var stage = stage(.busy(97), [.load])
        stage.comeDown()
        stage.run(0.1)
        #expect(stage.frame.flying.map(\.mark) == [.load] && stage.frame.marks.isEmpty)
        stage.run(0.4)
        let frame = stage.frame
        #expect(stage.spot == .panel && abs(frame.face.x - place.seat.x) < 1 && frame.face.size > 40 && frame.flying.isEmpty && frame.marks.isEmpty && frame.isBehind)
        // Looks to the window it is about, left and down.
        #expect(frame.face.lookX < -0.02 && frame.face.lookY > 0)
        stage.goUp()
        stage.run(1)
        #expect(stage.spot == .bar && stage.frame.marks.map(\.mark) == [.load])
    }

    /// Only the pointer brings out what is not wrong, in the bar's own ink, and it goes with it.
    @Test func whatIsNotWrongIsSaidOnlyWhenAsked() {
        for (mac, mark) in [(MacState.busy(60), Mark.load), (.with { $0.download = 30 }, .download), (.with { $0.isPlugged = true }, .bolt)] {
            var stage = stage(mac)
            #expect(stage.frame.marks.isEmpty)
            stage.hover(true)
            stage.run(0.6)
            #expect(stage.frame.marks.map(\.mark) == [mark] && !stage.frame.marks[0].isHot)
            stage.hover(false)
            stage.run(0.3)
            #expect(stage.frame.marks.isEmpty)
            stage.place.hasClock = false
            stage.hover(true)
            stage.run(0.6)
            #expect(stage.frame.marks.isEmpty)
        }
    }

    @Test func withReducedMotionItIsThereAtOnce() {
        var stage = stage(.busy(97), isStill: true)
        stage.trouble(.load, true)
        #expect(stage.frame.marks.first?.opacity == 1)
        stage.run(0.15)
        #expect(stage.isAtRest && stage.frame.face.eyes == .strained)
        stage.comeDown()
        #expect(stage.spot == .panel && stage.frame.flying.isEmpty)
        stage.run(1)
        #expect(stage.isAtRest)
    }

    @Test func inLowPowerModeItOnlyBlinks() {
        for (mac, troubles) in [(MacState.busy(60), [Block]()), (.busy(97), [.load]), (.calm, [.network]), (.with { $0.download = 30 }, [])] {
            var stage = stage(mac, troubles, isQuiet: true), shut = false
            stage.run(3)
            let first = stage.frame.face
            for _ in 0..<2400 {
                stage.run(1 / 120)
                var face = stage.frame.face
                shut = shut || face.openness < 0.2
                (face.openness, face.lookY, face.lookX) = (first.openness, face.lookY, face.lookX)
                #expect(abs(face.size - first.size) < 1e-3 && abs(face.lookX - first.lookX) < 1e-3 && abs(face.lookY - first.lookY) < 1e-3 && abs(face.tilt - first.tilt) < 1e-2)
            }
            // Pressed together they are two lines already.
            #expect(shut == (first.eyes != .strained))
        }
    }

    /// However it is interrupted, it comes to rest where it belongs.
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func interruptionsNeverLeaveItAstray(isStill: Bool, isQuiet: Bool) {
        var dice = Dice(seed: 7)
        for round in 0..<400 {
            var stage = stage(seed: Int32(round), isStill: isStill, isQuiet: isQuiet)
            for _ in 0..<16 {
                switch dice.roll() {
                case ..<0.34: stage.trouble(Stage.order[Int(dice.roll() * 4)], dice.roll() < 0.6)
                case ..<0.50: stage.isOpen ? stage.goUp() : stage.comeDown()
                case ..<0.58: stage.hover(dice.roll() < 0.6)
                case ..<0.66: stage.ask(dice.roll() < 0.2 ? nil : Stage.order[Int(dice.roll() * 4)])
                case ..<0.74: stage.poke(dice.roll() - 0.5)
                case ..<0.80: stage.enter(dice.roll() < 0.25 ? .zones : .block(Stage.order[Int(dice.roll() * 4)]))
                case ..<0.86: stage.leave()
                default: stage.read(.with { ($0.cpu, $0.download, $0.charge, $0.isPlugged) = (dice.roll() * 100, dice.roll() < 0.5 ? 0 : dice.roll() * 50, 5 + dice.roll() * 95, dice.roll() < 0.5) })
                }
                for _ in 0..<Int(dice.roll() * 40) {
                    stage.run(1 / 60)
                    #expect(stage.frame.face.y - stage.frame.face.size / 2 >= 0.2 - 1e-6)
                }
            }
            stage.hover(false)
            stage.read(.calm)
            stage.run(8)
            var waited = 0
            while !stage.isSettled, waited < 600 { stage.run(1 / 60); waited += 1 }
            let frame = stage.frame, troubles = stage.troubles
            #expect(stage.isSettled && frame.flying.isEmpty && frame.face.opacity == 1)
            #expect(stage.spot == (stage.isOpen ? stage.list == nil || stage.list == .zones ? .panel : .list : .bar))
            #expect(frame.marks.map(\.isHot) == (stage.spot == .bar && !troubles.isEmpty ? [true] : []))
            let x = stage.spot == .bar ? place.right - 10 : stage.spot == .list ? place.listSeat.x : place.seat.x
            #expect(abs(frame.face.x - x) < 0.05 && (frame.face.size < 1) == (stage.list == .zones))
        }
    }
}

@MainActor
struct ReelTests {
    private static let states: [(name: String, mac: MacState, troubles: [Block], most: Double)] = [
        ("calm", .with { $0.isPlugged = true }, [], 10), ("30 %", .busy(30), [], 15), ("60 %", .busy(60), [], 15), ("85 %", .busy(85), [], 15), ("download", .with { $0.download = 30 }, [], 15),
        ("panting", .busy(97), [.load], 18), ("weak", .with { $0.charge = 7 }, [.battery], 10), ("quota", .calm, [.quota], 10), ("offline", .calm, [.network], 10),
    ]

    private static func animations(_ layer: CALayer) -> [CAKeyframeAnimation] {
        (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CAKeyframeAnimation } + (layer.sublayers ?? []).flatMap(animations)
    }
    /// How many frames a second the system has to draw for it, on average and in the fullest second.
    private static func frames(_ stage: Stage, seconds: Double) -> (average: Double, most: Double) {
        var stage = stage, time = 0.0, drawn = [Double](repeating: 0, count: Int(seconds * Reel.framesPerSecond) + 300)
        let layers = XiaoyuanLayers()
        while time < seconds {
            let reel = Reel(of: stage)
            layers.play(reel, from: 0, ledge: stage.place.ledge, isDark: false, scale: 2)
            guard let next = reel.next else { break }
            for animation in animations(layers.root) {
                let start = animation.beginTime - layers.root.convertTime(0, from: nil)
                for i in Int((start * 30).rounded())..<Int(((start + animation.duration) * 30).rounded()) where Double(i) < next * 30 {
                    drawn[Int((time * 30).rounded()) + i] = max(drawn[Int((time * 30).rounded()) + i], Double(animation.preferredFrameRateRange.maximum) / 30)
                }
            }
            (stage, time) = (reel.end, time + next)
        }
        let whole = drawn.prefix(Int(seconds * 30))
        return (whole.reduce(0, +) / seconds, (0..<(whole.count - 30)).map { whole[$0..<($0 + 30)].reduce(0, +) }.max()!)
    }

    @Test func noStateTakesMoreFramesThanAgreed() {
        for (name, mac, troubles, most) in Self.states {
            let frames = Self.frames(stage(mac, troubles), seconds: 120)
            print("frames a second, \(name): \(frames)")
            #expect(frames.average <= most && frames.most <= 30.01, "\(name): \(frames)")
        }
        #expect(Self.frames(stage(isQuiet: true), seconds: 120).average <= 2)
    }

    @Test func standingStillNothingIsDrawnAndNothingComesNext() {
        for stage in [stage(.busy(97), [.load], isStill: true), { var stage = stage(); stage.know(false); stage.run(1); return stage }()] {
            let reel = Reel(of: stage), layers = XiaoyuanLayers()
            layers.play(reel, from: 0, ledge: 0, isDark: false, scale: 2)
            #expect(reel.next == nil && reel.frames.count == 1 && Self.animations(layers.root).isEmpty)
        }
        let layers = XiaoyuanLayers(), standing = Reel(standing: stage(.busy(97), [.load]))
        layers.play(standing, from: 0, ledge: 0, isDark: false, scale: 2)
        #expect(standing.next == nil && Self.animations(layers.root).isEmpty)
    }

    /// The next one starts exactly as this one ends.
    @Test func reelsJoin() {
        for (_, mac, troubles, _) in Self.states {
            var stage = stage(mac, troubles)
            for _ in 0..<6 {
                let reel = Reel(of: stage)
                guard let next = reel.next else { Issue.record(); return }
                #expect(reel.frames[Int((next * 30).rounded())] == reel.end.frame && reel.frames[0] == stage.frame)
                stage = reel.end
            }
        }
    }

    /// A reading too little different to see waits for the next breath, so that nothing is worked out anew for it.
    @Test func aReadingLittleDifferentIsNoReasonToStartAnew() {
        let stage = stage(.busy(50))
        #expect(stage.isLike(.busy(52)) && !stage.isLike(.busy(70)) && !stage.isLike(.with { ($0.cpu, $0.download) = (50, 60) }) && !stage.isLike(.with { ($0.cpu, $0.isPlugged) = (50, true) }))
    }
}

struct MotionTests {
    @Test func aHopIsThereInAFifthOfASecondAndWithNoStrengthNeverGoesTooFar() {
        let hop = (0...50).map { Motion.Curve.hop.at(Double($0) / 50) }, slow = (0...50).map { Motion.Curve.slow.at(Double($0) / 50) }
        #expect(hop[20] > 0.95 && hop.max()! > 1 && hop.max()! < 1.03)
        #expect(slow.max()! <= 1 && slow == slow.sorted())
    }
}
