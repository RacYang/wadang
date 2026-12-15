import CoreGraphics
import Foundation
import Testing
@testable import Wadang

/// Registry values captured on a MacBook Pro (M5 Pro, macOS 27.2.1) with a 35W adapter
/// while the battery was draining under load.
private func sample(batteryPower: UInt64 = 18446744073709513040, connected: Bool = true,
                    percent: Int = 16, toFull: Int = 65535) -> [String: Any] {
    [
        "CurrentCapacity": NSNumber(value: percent),
        "ExternalConnected": NSNumber(value: connected),
        "FullyCharged": NSNumber(value: false),
        "Voltage": NSNumber(value: 11089),
        "AvgTimeToFull": NSNumber(value: toFull),
        "PowerTelemetryData": ["SystemLoad": NSNumber(value: 71803), "SystemPowerIn": NSNumber(value: 33227)],
        // On macOS 27 the raw capacities exist only inside BatteryData.
        "BatteryData": [
            "BatteryPower": NSNumber(value: batteryPower),
            "AppleRawCurrentCapacity": NSNumber(value: 1033),
            "AppleRawMaxCapacity": NSNumber(value: 6246),
        ],
    ]
}

private func status(_ props: [String: Any], lowPower: Bool = false) -> BatteryStatus {
    let reading = BatteryReading.parse(props)!
    return BatteryStatus(reading: reading, averagedBatteryWatts: reading.batteryWatts,
                         averagedLoad: reading.systemLoadWatts, averagedAdapter: reading.adapterInWatts,
                         lowPowerMode: lowPower)
}

@MainActor
struct ParsingTests {
    @Test func wrappedBatteryPowerReadsAsNegative() throws {
        let reading = try #require(BatteryReading.parse(sample()))
        #expect(abs(reading.batteryWatts! - -38.576) < 0.001)
        #expect(reading.systemLoadWatts == 71.803)
        #expect(reading.adapterInWatts == 33.227)
        #expect(abs(reading.fullEnergyWh! - 69.26) < 0.01)
    }

    @Test func invalidTimeToFullIsDropped() throws {
        #expect(try #require(BatteryReading.parse(sample())).systemMinutesToFull == nil)
        #expect(try #require(BatteryReading.parse(sample(toFull: 95))).systemMinutesToFull == 95)
    }

    @Test func missingTelemetryLeavesPowerUnknown() throws {
        var props = sample()
        props["PowerTelemetryData"] = nil
        props["BatteryData"] = nil
        let reading = try #require(BatteryReading.parse(props))
        #expect(reading.batteryWatts == nil)
        #expect(reading.systemLoadWatts == nil)
        #expect(status(props).flow == .pluggedIdle)
        #expect(status(props).forecast == 0)
    }

    @Test func noChargeKeyMeansNoBattery() {
        #expect(BatteryReading.parse([:]) == nil)
    }
}

@MainActor
struct StatusTests {
    @Test func pluggedInButDraining() {
        let s = status(sample())
        #expect(s.flow == .pluggedDraining)
        // 38.6W for half an hour is more than the 16% left, so the whole charge is forecast to go.
        #expect(s.forecast == -0.16)
        // 11.45Wh left at 38.6W.
        #expect(s.minutesRemaining == 18)
    }

    @Test func charging() {
        let s = status(sample(batteryPower: 19008, percent: 42, toFull: 95))
        #expect(s.flow == .charging)
        #expect(abs(s.forecast - 19.008 * 0.5 / 69.26) < 0.001)
        #expect(s.minutesRemaining == 95)
    }

    @Test func chargingForecastStopsAtFull() {
        let s = status(sample(batteryPower: 90000, percent: 90))
        #expect(abs(s.forecast - 0.1) < 1e-9)
    }

    @Test func smallFlowIsIdle() {
        let s = status(sample(batteryPower: 600, percent: 80))
        #expect(s.flow == .pluggedIdle)
        #expect(s.forecast == 0)
        #expect(s.minutesRemaining == nil)
    }

    @Test func onBattery() {
        let s = status(sample(batteryPower: UInt64(bitPattern: -14000), connected: false, percent: 62))
        #expect(s.flow == .onBattery)
        #expect(s.forecast < 0)
    }
}

@MainActor
struct LabelTests {
    private func full(_ props: [String: Any]) -> [String: Any] {
        var p = props
        p["FullyCharged"] = NSNumber(value: true)
        return p
    }

    @Test func pluggedStates() {
        #expect(status(sample(batteryPower: 19200, percent: 42)).label == .charging)
        #expect(status(sample(batteryPower: 3000, percent: 42)).label == .slowCharging)
        #expect(status(sample(batteryPower: 0, percent: 80)).label == .chargingPaused)
        #expect(status(full(sample(batteryPower: 0, percent: 100))).label == .charged)
        #expect(status(sample()).label == .insufficientPower)
    }

    @Test func batteryStates() {
        let drain = UInt64(bitPattern: -9000)
        #expect(status(sample(batteryPower: drain, connected: false, percent: 63)).label == nil)
        #expect(status(sample(batteryPower: drain, connected: false, percent: 10)).label == .lowBattery)
        #expect(status(sample(batteryPower: drain, connected: false, percent: 18), lowPower: true).label == .lowPowerMode)
    }

    @Test func priority() {
        let drain = UInt64(bitPattern: -9000)
        // Low charge outranks Low Power Mode; a charger that cannot keep up outranks both.
        #expect(status(sample(batteryPower: drain, connected: false, percent: 8), lowPower: true).label == .lowBattery)
        #expect(status(sample(percent: 8), lowPower: true).label == .insufficientPower)
        #expect(status(sample(batteryPower: 19200, percent: 42), lowPower: true).label == .lowPowerMode)
    }

    @Test func missingPowerShowsNoGuess() {
        var props = sample(percent: 60)
        props["BatteryData"] = nil
        #expect(status(props).label == nil)
    }

    @Test func fullFlagNeedsThePlug() {
        let drain = UInt64(bitPattern: -9000)
        #expect(status(full(sample(batteryPower: drain, connected: false, percent: 100))).label == nil)
    }
}

@MainActor
struct ChargeTicksTests {
    private func count(_ look: ChargeTicks.Look, _ status: BatteryStatus, of ticks: Int = 51) -> Int {
        ChargeTicks.looks(status, count: ticks).count { $0 == look }
    }

    @Test func litToTheChargeWithTheHalfHoursChangeApart() {
        // 19 W into 69 Wh is 13.7% in half an hour: 42% becomes 55%.
        let looks = ChargeTicks.looks(status(sample(batteryPower: 19000, percent: 42)), count: 51)
        #expect(looks == (0..<51).map { $0 <= 21 ? .lit : $0 <= 27 ? .changing : .unlit })
        // Draining, what will be gone is taken from the lit end.
        let draining = status(sample(batteryPower: UInt64(bitPattern: -14000), connected: false, percent: 62))
        #expect(count(.lit, draining) == 26 && count(.changing, draining) == 6)
    }

    @Test func aTrickleStillChangesOneTick() {
        let charging = ChargeTicks.looks(status(sample(batteryPower: 1500, percent: 50)), count: 11)
        #expect(charging.firstIndex(of: .changing) == 6 && charging.count { $0 == .changing } == 1)
        let draining = ChargeTicks.looks(status(sample(batteryPower: UInt64(bitPattern: -1500), connected: false, percent: 55)), count: 11)
        #expect(draining.firstIndex(of: .changing) == 5 && draining.count { $0 == .changing } == 1)
    }

    @Test func nothingChangesWithoutPower() {
        #expect(count(.changing, status(sample(batteryPower: 0, percent: 80))) == 0)
        #expect(count(.lit, status(sample(batteryPower: 0, percent: 100))) == 51)
        // Full and still topping up: no tick is left to light.
        #expect(count(.changing, status(sample(batteryPower: 2000, percent: 100))) == 0)
    }
}

@MainActor
struct BatteryIconTests {
    private func icon(_ props: [String: Any]) -> MenuBarIcon.Tile { .battery(status(props)) }
    private func usesAccent(_ tile: MenuBarIcon.Tile) -> Bool { MenuBarIcon(parts: [.time("14:32"), .tile(tile)]).usesAccent }

    @Test func onBatteryItShowsABatteryAndPluggedInThePlug() {
        let battery = icon(sample(batteryPower: UInt64(bitPattern: -9000), connected: false, percent: 62))
        // 62% of twelve steps is the seventh; 9 W takes 6.5% in half an hour, under a step, so the last one lit changes.
        #expect(battery.sign == .battery && !battery.signAccent)
        #expect(battery.rays == (0...12).map { $0 < 7 ? .lit : $0 == 7 ? .changing : .unlit })
        #expect(icon(sample(batteryPower: 0, percent: 80)).sign == .plug)
    }

    @Test func accentOnlyWhenItWantsALook() {
        // Plugged in and still draining: the plug. Low: the battery and the rays.
        let undersupplied = icon(sample())
        #expect(undersupplied.sign == .plug && undersupplied.signAccent && !undersupplied.raysAccent)
        let low = icon(sample(batteryPower: UInt64(bitPattern: -9000), connected: false, percent: 8))
        #expect(low.signAccent && low.raysAccent && usesAccent(low))
        #expect(!usesAccent(icon(sample(batteryPower: 19000, percent: 5))))
    }

    @Test func smallPowerChangesKeepTheSameIcon() {
        #expect(icon(sample(batteryPower: 19000, percent: 42)) == icon(sample(batteryPower: 19200, percent: 42)))
    }
}

@MainActor
struct RhythmTests {
    @Test func onePulseRunsTheWholeCircuit() {
        // Plugged in, 33W in: the pulse comes up the cable, paced by the supply.
        let plugged = PanelRhythm(status: status(sample(batteryPower: 19008, percent: 42)))
        #expect(plugged.fromAdapter)
        #expect(plugged.interval.map { abs($0 - (1 + 40 / 33.227)) < 1e-9 } == true)
        // On battery nothing comes in: the pulse starts in the ring, paced by what the Mac uses.
        let battery = PanelRhythm(status: status(sample(batteryPower: UInt64(bitPattern: -30000), connected: false, percent: 62)))
        #expect(!battery.fromAdapter)
        #expect(battery.interval == 1.8)
    }

    @Test func morePowerPulsesMoreOften() {
        #expect(PanelRhythm.interval(14) > PanelRhythm.interval(30))
        #expect(PanelRhythm.interval(1) == 6)
        #expect(PanelRhythm.interval(200) == 1.8)
        // A pulse always finishes its run before the next starts.
        #expect(PanelRhythm.interval(200) > PanelRhythm.travel)
    }

    @Test func pulseEasesAlongItsRoute() {
        #expect(abs(PanelRhythm.arrival(0)) < 1e-12)
        #expect(abs(PanelRhythm.arrival(1) - PanelRhythm.travel) < 1e-12)
        #expect(abs(PanelRhythm.arrival(0.5) - PanelRhythm.travel / 2) < 1e-12)
        // Quicker round the ring than up the cable or down the use line.
        #expect(PanelRhythm.arrival(0.6) - PanelRhythm.arrival(0.4) < PanelRhythm.arrival(0.2) - PanelRhythm.arrival(0))
    }

    @Test func spotsFlareAsThePulseArrivesThenFade() {
        let arrive = PanelRhythm.arrival(0.5)
        #expect(abs(PanelRhythm.glow(at: 0.5, age: arrive) - 1) < 1e-9)
        #expect(PanelRhythm.glow(at: 0.5, age: arrive + 1) < 0.15)
        #expect(PanelRhythm.glow(at: 0.5, age: arrive - 0.3) < 0.01)
    }

    @Test func changingWattsNeverRestartsAPulseOnItsWay() {
        var schedule = PulseSchedule()
        // The first pulse leaves as the card shows.
        schedule.advance(to: 100, interval: 3)
        #expect(schedule.launches == [100])
        // Power jumps mid-run: the pulse on its way keeps its start, and the next leaves at the
        // new pace counted from it.
        schedule.advance(to: 101, interval: 1.8)
        #expect(schedule.launches == [100])
        schedule.advance(to: 101.9, interval: 1.8)
        #expect(schedule.launches == [100, 101.9])
        // Power stops: no new pulse, the ones out finish and go.
        schedule.advance(to: 104, interval: nil)
        #expect(schedule.launches == [100, 101.9])
        schedule.advance(to: 110, interval: nil)
        #expect(schedule.launches.isEmpty)
        // Power back: a pulse leaves at once, since the last one is long gone.
        schedule.advance(to: 110.1, interval: 3)
        #expect(schedule.launches == [110.1])
    }
}

@MainActor
struct TextAndAveragingTests {
    @Test func timeLine() {
        #expect(BatteryText.time(status(sample())) == "18 分钟后耗尽")
        #expect(BatteryText.time(status(sample(batteryPower: 19200, percent: 42, toFull: 95))) == "1 小时 35 分后充满")
        #expect(BatteryText.time(status(sample(batteryPower: 0, percent: 80))) == nil)
    }

    @Test func durations() {
        #expect(BatteryText.duration(18) == "18 分钟")
        #expect(BatteryText.duration(80) == "1 小时 20 分")
        #expect(BatteryText.duration(120) == "2 小时")
    }

    @Test func everyLabelIsFourCharacters() {
        let all: [BatteryStatus.Label] = [.lowBattery, .insufficientPower, .lowPowerMode, .charged,
                                          .slowCharging, .charging, .chargingPaused]
        #expect(all.allSatisfy { BatteryText.label($0).count == 4 })
    }

    @Test func averagerDropsOldSamples() {
        var avg = PowerAverager(window: 10)
        let reading = BatteryReading.parse(sample(batteryPower: 10000))!
        var other = reading
        other.batteryWatts = 30
        avg.add(reading, at: 0)
        avg.add(other, at: 5)
        #expect(avg.battery == 20)
        avg.add(other, at: 12)
        #expect(avg.battery == 30)
    }
}

/// Finder, Login Items and Activity Monitor read the app's name from the localized InfoPlist.strings.
/// A key with no value for a language compiles to the key itself ("CFBundleDisplayName").
struct AppNameTests {
    @Test(arguments: [("en", "Wadang"), ("zh-Hans", "瓦当")])
    func nameIsLocalized(language: String, name: String) throws {
        let url = try #require(Bundle.main.url(forResource: "InfoPlist", withExtension: "strings",
                                               subdirectory: nil, localization: language))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
        #expect(table["CFBundleDisplayName"] == name)
        #expect(table["CFBundleName"] == name)
    }
}
