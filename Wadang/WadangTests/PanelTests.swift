import AppKit
import Foundation
import Testing
@testable import Wadang

struct ModuleChoiceTests {
    private let scratch = ScratchDefaults()

    @Test func allThreeUntilAChoiceIsSaved() {
        #expect(!ModuleChoice.isSaved(in: scratch.defaults))
        #expect(ModuleChoice.load(from: scratch.defaults) == [.quota, .clock, .battery])
        ModuleChoice.save([.battery, .quota], to: scratch.defaults)
        // Always in the menu bar's order.
        #expect(ModuleChoice.load(from: scratch.defaults) == [.quota, .battery])
        scratch.defaults.set(["nothing known"], forKey: ModuleChoice.defaultsKey)
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
    }

    @Test func theLastOneStays() {
        #expect(ModuleChoice.toggled([.quota, .clock], .clock, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.quota], .quota, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.battery], .clock, hasBattery: true) == [.clock, .battery])
    }

    @Test func aMacWithoutABatteryNeverShowsItAndIsNeverEmpty() {
        #expect(ModuleChoice.shown(Module.allCases, hasBattery: false) == [.quota, .clock])
        #expect(ModuleChoice.shown([.battery], hasBattery: false) == [.clock])
        #expect(ModuleChoice.toggled([.clock, .battery], .clock, hasBattery: false) == [.clock, .battery])
    }
}

struct ArrangementTests {
    private func seats(_ modules: [Module], _ focus: Module?) -> [Module: Seat] {
        Dictionary(uniqueKeysWithValues: Arrangement(modules: modules, focus: focus).places.map { ($0.module, $0.seat) })
    }

    @Test func threeOpenAsTheMenuBarHasThemAndGoRound() {
        #expect(seats(Module.allCases, nil) == [.quota: .left, .clock: .center, .battery: .right])
        #expect(seats(Module.allCases, .battery) == [.clock: .left, .battery: .center, .quota: .right])
        #expect(seats(Module.allCases, .quota) == [.battery: .left, .quota: .center, .clock: .right])
        #expect(Arrangement(modules: Module.allCases).width == 440)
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
        for modules in [Module.allCases, [.quota, .battery], [.clock]] {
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
        func points(_ seat: Seat) -> [CGPoint] { SideDial.spots(seat).map { Print.point($0.degrees, 0.92 * seat.radius) } }
        let left = points(.left), right = points(.right)
        #expect(left.count == 38 && right.count == 38)
        for p in left { #expect(right.contains { abs($0.x + p.x) < 1e-6 && abs($0.y - p.y) < 1e-6 }) }
    }

    @Test func itLightsFromTheBottomToTheLevel() {
        func lit(_ level: Double?) -> Int { (0...SideDial.steps).count { SideDial(seat: .left, level: level, color: .black).isLit($0) } }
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
