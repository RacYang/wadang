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

    @Test func theCPUStandsForBothUnlessOnlyTheMemoryIsShort() {
        #expect(load(38, 92).shown == .cpu && load(38, 92, short: true).shown == .memory)
        #expect(load(90, 95, short: true).shown == .cpu && load(38, nil, short: true).shown == .cpu)
    }

    @Test func itWantsALookFromNinetyPercentOrWhenTheSystemSaysMemoryIsShort() {
        #expect(!load(89, 99).cpuIsHigh && load(90, 10).needsAttention(.cpu) && load(5, 40, short: true).needsAttention(.memory))
    }
}
