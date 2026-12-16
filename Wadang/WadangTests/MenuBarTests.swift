import AppKit
import Testing
@testable import Wadang

struct ReportsTests {
    private let all = Set(Block.allCases)

    @Test func noConnectionIsSaidAfterThreeSecondsAndTheRestAtOnce() {
        var reports = Reports()
        #expect(reports.update([.network, .load], on: all, at: 0) == 3 && reports.shown == [.load])
        #expect(reports.update([.network, .load], on: all, at: 2) == 1 && reports.shown == [.load])
        #expect(reports.update([.network, .load], on: all, at: 3) == nil && reports.shown == [.load, .network])
    }

    @Test func aMomentWithoutANetworkIsNotSaid() {
        var reports = Reports()
        _ = reports.update([.network], on: all, at: 0)
        _ = reports.update([], on: all, at: 2)
        // It starts over.
        #expect(reports.update([.network], on: all, at: 4) == 3 && reports.shown.isEmpty)
    }

    @Test func aMarkGoesTenSecondsAfterItIsOver() {
        var reports = Reports()
        _ = reports.update([.load], on: all, at: 0)
        #expect(reports.update([], on: all, at: 5) == 10 && reports.shown == [.load])
        // High again in between: it never went.
        #expect(reports.update([.load], on: all, at: 9) == nil && reports.shown == [.load])
        _ = reports.update([], on: all, at: 10)
        #expect(reports.update([], on: all, at: 20) == nil && reports.shown.isEmpty)
    }

    @Test func whatIsTurnedOffGoesAtOnce() {
        var reports = Reports()
        _ = reports.update([.load, .quota], on: all, at: 0)
        #expect(reports.update([.quota], on: [.quota], at: 1) == nil && reports.shown == [.quota])
    }
}

@MainActor
struct MenuBarPictureTests {
    /// With the clock on it is as wide whatever it says, so nothing on the bar ever moves for it.
    @Test func theWidthNeverGoesWithWhatIsSaid() {
        let time = MenuBarPicture.width(of: "14:32"), lead = MenuBarPicture.lead
        #expect(time == time.rounded() && time == MenuBarPicture.width(of: "00:00"))
        let calm = MenuBarPicture(time: "14:32", hasXiaoyuan: true), saying = MenuBarPicture(time: "14:32", hasXiaoyuan: true, isSaying: true)
        #expect(calm.width == lead + time + Stage.markRoom + Stage.small && saying.width == calm.width)
        // With no time to keep in its place it grows to the left only while there is something.
        #expect(MenuBarPicture(hasXiaoyuan: true).width == 28 && MenuBarPicture(hasXiaoyuan: true, isSaying: true).width == 43)
        // With only the clock on there is nothing in a colour of its own.
        let clock = MenuBarPicture(time: "14:32", hasXiaoyuan: false)
        #expect(clock.width == lead + time && clock.image().isTemplate && !calm.image().isTemplate)
    }
}
