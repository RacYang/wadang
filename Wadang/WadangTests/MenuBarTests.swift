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
    @Test func theWidthIsTheMarksTheTimeAndTheLittleOne() {
        let time = MenuBarPicture.width(of: "14:32")
        #expect(time == time.rounded() && time == MenuBarPicture.width(of: "00:00"))
        let lead = MenuBarPicture.lead
        #expect(MenuBarPicture(time: "14:32", room: 0).width == lead + time + Stage.boltRoom + Stage.small)
        #expect(MenuBarPicture(time: "14:32", room: 16).width == lead + 16 + time + Stage.boltRoom + Stage.small)
        #expect(MenuBarPicture(time: nil, room: 16).width == lead + 16 + Stage.small)
        // With only the clock on there is nothing in a colour of its own.
        #expect(MenuBarPicture(time: "14:32").width == lead + time && MenuBarPicture(time: "14:32").image().isTemplate)
        #expect(!MenuBarPicture(time: "14:32", room: 0).image().isTemplate)
    }
}
