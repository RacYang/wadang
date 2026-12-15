import Foundation
import Testing
@testable import Wadang

struct CPUMeterTests {
    @Test func theShareIsTheBusyPartOfTheWindow() {
        var meter = CPUMeter(window: 10)
        meter.add(.init(busy: 1000, idle: 9000), at: 0)
        #expect(meter.share == nil)
        meter.add(.init(busy: 1030, idle: 9070), at: 2)
        #expect(meter.share == 0.3)
        // Nothing but idle from there on: once the window has passed the busy spell is forgotten.
        for i in 1...5 { meter.add(.init(busy: 1030, idle: 9070 + UInt32(i) * 100), at: 2 + Double(i) * 2) }
        #expect(meter.share == 0)
    }

    @Test func countersThatRunOverGoOn() {
        var meter = CPUMeter()
        meter.add(.init(busy: .max - 9, idle: .max - 49), at: 0)
        meter.add(.init(busy: 10, idle: 30), at: 2)
        #expect(meter.share == 0.2)
    }

    @Test func thisMacsFiguresAreInRange() throws {
        let ticks = try #require(LoadReader.ticks())
        #expect(ticks.busy > 0 && ticks.idle > 0)
        #expect((0...100).contains(try #require(LoadReader.memoryPressure())))
    }
}

struct LoadStatusTests {
    private func load(_ cpu: Int, _ memory: Int?, short: Bool = false) -> LoadStatus { LoadStatus(cpu: cpu, memory: memory, memoryIsShort: short) }

    @Test func theTighterOneStandsForBoth() {
        #expect(load(38, 62).tighter == .memory && load(71, 62).tighter == .cpu)
        // What wants a look comes before what is only higher.
        #expect(load(90, 95).tighter == .cpu && load(80, 70, short: true).tighter == .memory)
        // Both do: the higher.
        #expect(load(92, 96, short: true).tighter == .memory)
        #expect(load(38, nil).tighter == .cpu)
    }

    @Test func accentFromNinetyPercentOrWhenTheSystemSaysMemoryIsShort() {
        #expect(!load(89, 99).cpuIsHigh && load(90, 10).needsAttention(.cpu) && load(5, 40, short: true).needsAttention(.memory))
        let tile = MenuBarIcon.Tile.load(load(96, 62))
        #expect(tile.raysAccent && !tile.signAccent && tile.rays.allSatisfy { $0 == .lit })
        // Only what is drawn wants the look: here the memory, which has no figure.
        #expect(!MenuBarIcon.Tile.load(load(20, nil, short: true)).raysAccent)
        #expect(MenuBarIcon.Tile.load(nil) == MenuBarIcon.Tile(sign: .pulse, isFaint: true))
    }
}
