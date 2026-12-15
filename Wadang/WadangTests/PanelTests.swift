import AppKit
import Foundation
import Testing
@testable import Wadang

struct ModuleChoiceTests {
    private let scratch = ScratchDefaults()

    @Test func allUntilAChoiceIsSaved() {
        #expect(!ModuleChoice.isSaved(in: scratch.defaults))
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
        ModuleChoice.save([.battery, .quota], to: scratch.defaults)
        // Always in the menu bar's order.
        #expect(ModuleChoice.load(from: scratch.defaults) == [.quota, .battery])
        scratch.defaults.set(["nothing known"], forKey: ModuleChoice.defaultsKey)
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
    }

    /// 1.0.6 saved only what was chosen of its three modules.
    @Test func aChoiceFromBeforeTheNewModulesKeepsWhatWasOffAndShowsTheNewOnes() {
        scratch.defaults.set(["quota", "clock", "battery"], forKey: ModuleChoice.defaultsKey)
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
        scratch.defaults.set(["battery"], forKey: ModuleChoice.defaultsKey)
        let upgraded = ModuleChoice.load(from: scratch.defaults)
        #expect(upgraded == [.network, .load, .battery])
        // From the first choice made after that, a new module turned off stays off.
        ModuleChoice.save(ModuleChoice.toggled(upgraded, .network, hasBattery: true), to: scratch.defaults)
        #expect(ModuleChoice.load(from: scratch.defaults) == [.load, .battery])
    }

    @Test func theLastOneStays() {
        #expect(ModuleChoice.toggled([.quota, .clock], .clock, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.quota], .quota, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.battery], .clock, hasBattery: true) == [.clock, .battery])
    }

    @Test func aMacWithoutABatteryNeverShowsItAndIsNeverEmpty() {
        #expect(ModuleChoice.shown(Module.allCases, hasBattery: false) == [.quota, .network, .clock, .load])
        #expect(ModuleChoice.shown([.battery], hasBattery: false) == [.clock])
        #expect(ModuleChoice.toggled([.clock, .battery], .clock, hasBattery: false) == [.clock, .battery])
    }
}

struct ArrangementTests {
    private func seats(_ modules: [Module], _ focus: Module?) -> [Module: Seat] {
        Dictionary(uniqueKeysWithValues: Arrangement(modules: modules, focus: focus).places.map { ($0.module, $0.seat) })
    }

    private func xs(_ modules: [Module], _ focus: Module? = nil) -> [CGFloat] { Arrangement(modules: modules, focus: focus).places.map(\.x) }
    private let three: [Module] = [.quota, .clock, .battery], four: [Module] = [.quota, .network, .clock, .load]

    @Test func fiveOpenAsTheMenuBarHasThemAndGoRound() {
        #expect(seats(Module.allCases, nil) == [.quota: .farLeft, .network: .left, .clock: .center, .load: .right, .battery: .farRight])
        #expect(xs(Module.allCases) == [72, 174, 306, 438, 540])
        #expect(seats(Module.allCases, .battery) == [.clock: .farLeft, .load: .left, .battery: .center, .quota: .right, .network: .farRight])
        #expect(seats(Module.allCases, .quota) == [.load: .farLeft, .battery: .left, .quota: .center, .network: .right, .clock: .farRight])
        #expect(Arrangement(modules: Module.allCases).width == 612)
    }

    @Test func fourHaveTwoOnTheLeft() {
        #expect(seats(four, nil) == [.quota: .farLeft, .network: .left, .clock: .center, .load: .right])
        #expect(xs(four) == [72, 174, 306, 438])
        #expect(seats(four, .quota) == [.clock: .farLeft, .load: .left, .quota: .center, .network: .right])
        #expect(Arrangement(modules: four).width == 526)
    }

    @Test func threeGoRound() {
        #expect(seats(three, nil) == [.quota: .left, .clock: .center, .battery: .right])
        #expect(seats(three, .battery) == [.clock: .left, .battery: .center, .quota: .right])
        #expect(seats(three, .quota) == [.battery: .left, .quota: .center, .clock: .right])
        #expect(Arrangement(modules: three).width == 440)
    }

    @Test func twoKeepTheirSidesAndTradeSizes() {
        #expect(seats([.clock, .battery], nil) == [.clock: .left, .battery: .center])
        #expect(seats([.clock, .battery], .clock) == [.clock: .center, .battery: .right])
        for focus in [Module.clock, .battery] {
            let arrangement = Arrangement(modules: [.clock, .battery], focus: focus), x = arrangement.places.map(\.x)
            #expect(arrangement.width == 330 && x[0] < x[1])
        }
    }

    @Test func oneIsAloneAndAModuleNotShownIsNeverInFocus() {
        #expect(seats([.quota], nil) == [.quota: .center])
        #expect(Arrangement(modules: [.quota]).width == 220)
        #expect(Arrangement(modules: [.quota, .clock], focus: .battery).focus == .clock)
    }

    @Test func everyCircleIsInsideThePanel() {
        for modules in [Module.allCases, four, three, [.quota, .battery], [.clock]] {
            for focus in modules {
                let arrangement = Arrangement(modules: modules, focus: focus)
                for place in arrangement.places {
                    let r = place.seat.radius + place.seat.rim
                    #expect(place.x - r >= 11 && place.x + r <= arrangement.width - 11)
                }
            }
        }
    }
}

struct SideDialTests {
    @Test func theTwoSidesMirrorEachOtherClearOfTheBigCircle() {
        for (one, other) in [(Seat.left, Seat.right), (.farLeft, .farRight)] {
            func points(_ seat: Seat) -> [CGPoint] { SideDial.spots(seat, opening: 20).map { Print.point($0.degrees, 0.92 * seat.radius) } }
            let left = points(one), right = points(other), front = one.front!
            #expect(left.count == right.count && left.count > 30)
            for p in left {
                #expect(right.contains { abs($0.x + p.x) < 1e-6 && abs($0.y - p.y) < 1e-6 })
                #expect(hypot(p.x - one.frontOffset, p.y) > front.radius + front.seam)
                // Clear of the opening at the bottom, where the name is.
                #expect(p.y < 0 || abs(atan2(p.x, p.y)) * 180 / .pi > 20 - 1e-6)
            }
        }
    }

    @Test func itLightsFromTheBottomToTheLevel() {
        func lit(_ level: Double?) -> Int { (0...SideDial.steps).count { SideDial(level: level, color: .black, reading: .none, foot: .none).isLit($0) } }
        #expect([nil, 0, 0.52, 1].map(lit) == [0, 1, 14, 26])
    }
}

@MainActor
struct PanelStateTests {
    @Test func escapeGoesBackBeforeItCloses() {
        let state = PanelState()
        #expect(!state.back())
        state.bring(.battery)
        state.open(.use)
        #expect(state.back() && state.drill == nil && state.focus == .battery)
        // Bringing another circle to the middle, or closing the panel, drops what was open.
        state.open(.use)
        state.bring(.quota)
        #expect(state.drill == nil)
        state.open(.parts(.claude))
        state.reset()
        #expect(state.drill == nil && state.focus == nil)
    }
}

struct HandSpotTests {
    @Test func theSecondFigureStaysByItsTickUnlessTheHandIsThere() {
        let size = CGSize(width: 30, height: 22), r = 0.6 * Seat.center.radius
        // The hand is across the dial: the figure is right by its tick.
        #expect(Print.spotClearOfHand(40, hand: -30, size: size) == Print.point(40, r))
        // Every pair of hand and tick, including where the two point the same way.
        for hand in stride(from: -130.0, through: 130, by: 5) {
            for tick in stride(from: -130.0, through: 130, by: 5) {
                let c = Print.spotClearOfHand(tick, hand: hand, size: size)
                let box = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
                #expect(!stride(from: 0.0, through: 0.84, by: 0.02).contains { box.contains(Print.point(hand, $0 * Seat.center.radius)) }, "\(hand) \(tick)")
                // Above the main figure.
                #expect(box.maxY < 23)
            }
        }
    }
}

struct LabelSpotTests {
    private func boxes(_ middles: [Double], _ widths: [CGFloat]) -> [CGRect] {
        zip(Print.labelSpots(middles, radius: 49, widths: widths), widths).map { CGRect(x: $0.x - $1 / 2, y: $0.y - 12.5, width: $1, height: 25) }
    }

    @Test func labelsOfShortRunsStandApart() {
        // Three one-tick runs at either end of the scale, and five even parts with long names.
        let cases: [([Double], [CGFloat])] = [
            ([-130, -120, -110, 12], [30, 34, 32, 22]), ([-12, 110, 120, 130], [30, 34, 32, 22]),
            ([-108, -54, 0, 54, 108], [28, 20, 42, 50, 44]),
        ]
        for (middles, widths) in cases {
            let boxes = boxes(middles, widths)
            for i in boxes.indices {
                for j in boxes.indices where j > i { #expect(!boxes[i].intersects(boxes[j]), "\(middles) \(i) \(j)") }
                // Clear of the scale.
                #expect(abs(boxes[i].midX) + widths[i] / 2 <= 66)
            }
        }
    }

    @Test func aLabelWithRoomStaysByItsRun() {
        let spot = Print.labelSpots([0], radius: 49, widths: [30])[0]
        #expect(abs(spot.x) < 1e-9 && abs(spot.y + 49) < 1e-9)
    }
}
