import CoreGraphics
import Foundation
import Testing
@testable import Wadang

struct StageTests {
    private static let place = Stage.Place(right: 1250, middle: 12, seat: CGPoint(x: 1187, y: 71.2), ledge: 79.6,
                                           windows: [.load: CGPoint(x: 978, y: 170), .network: CGPoint(x: 1184, y: 130), .battery: CGPoint(x: 1137, y: 260), .quota: CGPoint(x: 1237, y: 260)])

    private func stage(isNight: Bool = false, isStill: Bool = false, _ before: ((inout Stage) -> Void)...) -> Stage {
        var stage = Stage()
        stage.place = Self.place
        stage.isStill = isStill
        stage.turn(night: isNight)
        stage.run(2)
        for act in before { act(&stage); stage.run(8) }
        return stage
    }

    private func on(_ block: Block) -> (inout Stage) -> Void { { $0.trouble(block, true) } }
    private func off(_ block: Block) -> (inout Stage) -> Void { { $0.trouble(block, false) } }

    /// As long as in the design that was accepted, by day and at night, to a frame or two.
    @Test func everyReactionTakesAsLongAsDesigned() {
        let open: (inout Stage) -> Void = { $0.comeDown() }, close: (inout Stage) -> Void = { $0.goUp() }
        func check(_ name: String, _ day: Double, _ night: Double?, _ act: (inout Stage) -> Void, after before: [(inout Stage) -> Void] = []) {
            for (isNight, expected) in [(false, Optional(day)), (true, night)] {
                guard let expected else { continue }
                var stage = stage(isNight: isNight)
                for act in before { act(&stage); stage.run(8) }
                act(&stage)
                let time = Double(stage.ahead().frames.count - 1) / Stage.framesPerSecond
                #expect(abs(time - expected) < 0.045, "\(name) \(isNight ? "at night" : "by day"): \(time), not \(expected)")
            }
        }
        check("first", 0.55, 0.80, on(.network))
        check("another", 0.55, 0.80, on(.quota), after: [on(.network)])
        check("one over", 0.63, 0.88, off(.network), after: [on(.network), on(.quota)])
        check("all over", 0.62, 0.87, off(.network), after: [on(.network)])
        check("plugged in", 0.72, 0.75) { $0.plug(true) }
        check("unplugged", 0.72, 0.75, { $0.plug(false) }, after: [{ $0.plug(true) }])
        check("read", 0.20, 0.20, { $0.know(true) }, after: [{ $0.know(false) }])
        check("in the panel", 0.50, 0.75, on(.network), after: [open])
        check("pointer on", 0.22, nil) { $0.hover(true) }
        check("pointer off", 0.50, 0.75, { $0.hover(false) }, after: [{ $0.hover(true) }])
        check("open", 0.80, nil, open)
        check("close", 0.81, 1.26, close, after: [on(.network), open])
        check("poke", 1.25, 1.50, { $0.poke(0.5) }, after: [open])
        check("three pokes", 2.20, 2.45, { $0.poke(0); $0.poke(0); $0.poke(0) }, after: [open])
        check("stroke", 1.10, 1.35, { $0.pet(1) }, after: [open])
    }

    @Test func itsRoomIsWholePointsAndHoldsEveryMark() {
        #expect(Stage.width([], isPlugged: false, isShortOfPower: false) == 20 && Stage.width([], isPlugged: true, isShortOfPower: false) == 26)
        for bits in 1..<16 {
            let blocks = Stage.order.filter { bits >> $0.rawValue & 1 == 1 }
            var stage = stage()
            for block in blocks { stage.trouble(block, true) }
            stage.run(8)
            let frame = stage.frame
            #expect(frame.marks.map(\.block).sorted() == blocks.sorted() && stage.room == stage.room.rounded())
            // It is at the left end, the marks are right of it, apart, and end at the time.
            #expect(abs(frame.face.x - Stage.small / 2 - (Self.place.right - stage.room)) < 1e-6)
            let edges = frame.marks.sorted { $0.x < $1.x }.map { ($0.x - Mark.of($0.block, isOnPower: false).width * $0.scale / 2, $0.x + Mark.of($0.block, isOnPower: false).width * $0.scale / 2) }
            #expect(edges[0].0 > frame.face.x + Stage.small / 2 && abs(edges.last!.1 - Self.place.right) < 1e-6)
            for (a, b) in zip(edges, edges.dropFirst()) { #expect(b.0 > a.1) }
        }
    }

    @Test func thereIsOneOfItAndAllMarksFlyToTheirWindows() {
        var stage = stage(on(.network), on(.quota))
        stage.comeDown()
        let (frames, end) = stage.ahead()
        #expect(frames[1].flying.count == 2 && frames.allSatisfy { $0.spot == .bar || $0.marks.isEmpty })
        // Landed after 0.3 s, big, in its seat.
        #expect(frames[19].spot == .panel && abs(frames[19].face.x - Self.place.seat.x) < 1 && abs(frames[19].face.size - Stage.large) < 1)
        #expect(end.frame.flying.isEmpty && end.held.isEmpty && end.troubles == [.network, .quota])
    }

    @Test func atNightItSleepsUntilThereIsSomething() {
        let asleep = stage(isNight: true)
        #expect(asleep.frame.face.eyes == 0)
        #expect(stage(isNight: true, on(.load)).frame.face.eyes == 1 && stage(isNight: true, { $0.hover(true) }).frame.face.eyes == 1)
        #expect(stage(isNight: true, on(.load), off(.load)).frame.face.eyes == 0)
    }

    /// A pointer that hardly moves is not followed again: each time costs a little.
    @Test func itLooksAtThePointerAndNotAgainForASmallStep() {
        var stage = stage()
        stage.comeDown()
        stage = stage.ahead().end
        stage.watch(CGPoint(x: 1000, y: 200))
        #expect(stage.isMoving && stage.glance(at: CGPoint(x: 1002, y: 200)) == nil && stage.glance(at: CGPoint(x: 1400, y: 300)) != nil)
    }

    @Test func withReducedMotionItIsThereAtOnce() {
        var stage = stage(isStill: true)
        stage.trouble(.network, true)
        #expect(stage.ahead().frames.count <= 2 && stage.frame.marks.first?.opacity == 1)
        stage.comeDown()
        #expect(stage.spot == .panel && stage.frame.face.size == Stage.large && stage.frame.flying.isEmpty)
        stage.watch(CGPoint(x: 1000, y: 200))
        #expect(stage.ahead().frames.count == 1)
    }

    /// However it is interrupted, it comes to rest where it belongs and never leaves the screen.
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func interruptionsNeverLeaveItAstray(isStill: Bool, isNight: Bool) {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 16807 % 2_147_483_647; return Double(seed) / 2_147_483_647 }
        for _ in 0..<800 {
            var stage = stage(isNight: isNight, isStill: isStill)
            for _ in 0..<14 {
                switch random() {
                case ..<0.45: stage.trouble(Stage.order[Int(random() * 4)], random() < 0.6)
                case ..<0.65: stage.isOpen ? stage.goUp() : stage.comeDown()
                case ..<0.70: stage.duck(stage.isOpen && !stage.isDucked)
                case ..<0.78: stage.poke(random() - 0.5)
                case ..<0.84: stage.pet(random())
                case ..<0.90: stage.watch(CGPoint(x: random() * 500 + 800, y: random() * 300))
                case ..<0.95: stage.plug(random() < 0.5)
                default: stage.hover(random() < 0.5)
                }
                for _ in 0..<Int(random() * 30) {
                    stage.run(1 / 60)
                    #expect(stage.frame.face.y - stage.frame.face.size / 2 >= -1e-6)
                }
            }
            let (frames, end) = stage.ahead(), frame = end.frame
            #expect(!end.isMoving && frames.count < 300)
            #expect(end.spot == (end.isOpen ? .panel : .bar) && frame.flying.isEmpty)
            if end.isOpen {
                #expect(end.held.isEmpty && frame.face.size == Stage.large && abs(frame.face.x - Self.place.seat.x) < 1e-6)
                // Behind its window, or out of sight below the edge while a list is open.
                #expect(end.isDucked ? frame.face.y - Stage.large / 2 >= Self.place.ledge : abs(frame.face.y - Self.place.seat.y) < 1e-6)
            } else {
                #expect(end.held == end.troubles && frame.marks.allSatisfy { $0.opacity == 1 && abs($0.scale - Mark.scale) < 1e-6 })
                #expect(frame.face.size == Stage.small && frame.face.y == Self.place.middle && abs(frame.face.x - (Self.place.right - end.room + 10)) < 1e-6)
                #expect((frame.bolt != nil) == (end.held.isEmpty && end.isPlugged))
                #expect(frame.face.eyes == (!end.held.isEmpty || !isNight || end.isHovered ? 1 : 0))
            }
        }
    }
}

struct MotionTests {
    @Test func aHopIsThereInAFifthOfASecondAndAtNightNeverGoesTooFar() {
        let hop = (0...50).map { Motion.Curve.hop.at(Double($0) / 50) }, slow = (0...50).map { Motion.Curve.slow.at(Double($0) / 50) }
        #expect(hop[20] > 0.95 && hop.max()! > 1 && hop.max()! < 1.03)
        #expect(slow.max()! <= 1 && slow == slow.sorted())
    }
}
