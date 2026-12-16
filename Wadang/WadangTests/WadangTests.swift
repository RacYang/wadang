import CoreGraphics
import Foundation
import Testing
@testable import Wadang

/// Registry values captured on a MacBook Pro (M5 Pro, macOS 27.2.1) with a 35W adapter
/// while the battery was draining under load.
private func sample(batteryPower: UInt64 = 18446744073709513040, connected: Bool = true,
                    percent: Int = 16, toFull: Int = 65535, charges: Bool = true) -> [String: Any] {
    [
        "IsCharging": NSNumber(value: connected && charges),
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

/// As if the power had been the same for the last minutes.
private func status(_ props: [String: Any], lowPower: Bool = false) -> BatteryStatus {
    let reading = BatteryReading.parse(props)!, watts = reading.batteryWatts
    let trend = PowerTrend(battery: watts, load: reading.systemLoadWatts, adapter: reading.adapterInWatts,
                           isFalling: watts.map { $0 < 0 } ?? false, isMeasured: watts != nil, minutesToFull: reading.systemMinutesToFull)
    return BatteryStatus(reading: reading, trend: trend, lowPowerMode: lowPower)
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
        #expect(status(props).flow == .charging)
        #expect(status(props).forecast == 0 && status(props).minutesRemaining == nil)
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
        #expect(s.forecast == 0)
        #expect(s.minutesRemaining == 95)
    }

    /// Full, or held at a charge limit: the system lets the charge go down a few percent by itself.
    @Test func goingDownWhileTheSystemDoesNotChargeIsNoTrouble() {
        let s = status(sample(batteryPower: UInt64(bitPattern: -3000), percent: 79, charges: false))
        #expect(s.flow == .pluggedIdle && !s.needsAttention)
        #expect(s.forecast == 0 && s.minutesRemaining == nil)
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
        #expect(status(sample(batteryPower: 0, percent: 80, charges: false)).label == .chargingPaused)
        #expect(status(full(sample(batteryPower: 0, percent: 100, charges: false))).label == .charged)
        #expect(status(sample()).label == .insufficientPower)
    }

    /// Its picture says it already: the word is only for VoiceOver.
    @Test func theStateIsSpokenButNotWritten() {
        let list = PanelList.battery(status(sample(batteryPower: 0, percent: 80, charges: false)), use: nil)
        #expect(list.note == nil && list.spokenTitle.contains("暂停充电"))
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
struct TextAndAveragingTests {
    @Test func timeLine() {
        #expect(BatteryText.time(status(sample())) == "18 分钟后耗尽")
        #expect(BatteryText.time(status(sample(batteryPower: 19200, percent: 42, toFull: 95))) == "1 小时 35 分后充满")
        #expect(BatteryText.time(status(sample(batteryPower: 0, percent: 80, charges: false))) == nil)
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
}

/// What the system says update by update, and what is made of it.
@MainActor
struct PowerHistoryTests {
    /// A minute each: the mean watts supplied and used, the charge at its end, and the watts into the
    /// battery in its last second.
    private struct Minute {
        var supply: Double, use: Double, percent: Int, last: Double?
        init(_ supply: Double, _ use: Double, _ percent: Int, last: Double? = nil) { (self.supply, self.use, self.percent, self.last) = (supply, use, percent, last) }
    }

    private func reading(at minute: Int, _ sums: (into: Double, out: Double, supply: Double, use: Double), _ now: Minute, plugged: Bool, charges: Bool, toFull: Int) -> BatteryReading {
        func n(_ value: Double) -> NSNumber { NSNumber(value: Int64(value * 1000)) }
        func count(_ minutes: Int) -> NSNumber { NSNumber(value: minutes * 60) }
        var props = sample(batteryPower: UInt64(bitPattern: Int64((now.last ?? now.supply - now.use) * 1000)), connected: plugged, percent: now.percent, toFull: toFull, charges: charges)
        props["UpdateTime"] = NSNumber(value: 1_797_395_883 + minute * 60)
        props["PowerTelemetryData"] = [
            "SystemLoad": n(now.use), "SystemPowerIn": n(now.supply),
            "AccumulatedBatteryPower": n(sums.into), "BatteryPowerAccumulatorCount": count(minute), "AccumulatedBatteryDischarge": n(sums.out), "BatteryDischargeAccumulatorCount": count(0),
            "AccumulatedSystemLoad": n(sums.use), "SystemLoadAccumulatorCount": count(minute), "AccumulatedSystemPowerIn": n(sums.supply), "SystemPowerInAccumulatorCount": count(minute),
        ]
        return BatteryReading.parse(props)!
    }

    /// What is shown after each minute. Every update is looked at many times over, as the app does.
    private func shown(_ minutes: [Minute], plugged: Bool = true, charges: Bool = true, toFull: [Int] = []) -> [BatteryStatus] {
        var history = PowerHistory(), sums = (into: 0.0, out: 0.0, supply: 0.0, use: 0.0)
        return minutes.enumerated().map { i, minute in
            let net = (minute.supply - minute.use) * 60
            if net > 0 { sums.into += net } else { sums.out += net }
            (sums.supply, sums.use) = (sums.supply + minute.supply * 60, sums.use + minute.use * 60)
            let new = reading(at: i, sums, minute, plugged: plugged, charges: charges, toFull: i < toFull.count ? toFull[i] : 65535)
            for _ in 0..<30 { history.add(new) }
            return BatteryStatus(reading: new, trend: history.trend, lowPowerMode: false)
        }
    }

    /// 2026-12-15, a 35 W charger at 100%: the second the update fell on took 1.6 W out of the
    /// battery, the minute around it put 2.6 W in.
    @Test func oneMomentOfWorkIsNotLosingCharge() {
        let steady = Minute(26, 23.4, 100), caught = Minute(26, 23.4, 100, last: -1.6)
        let all = shown([steady, steady, caught, steady, caught, caught, caught, caught])
        #expect(all.allSatisfy { !$0.needsAttention && $0.flow == .charging && $0.forecast == 0 })
        #expect(abs(all.last!.batteryWatts! - 2.6) < 0.01)
    }

    /// Minutes of heavy work, made up for after, with the percentage still at the top.
    @Test func burstsThatAreMadeUpForAreNotLosingCharge() {
        let work = Minute(33, 48, 99), rest = Minute(30, 12, 99)
        #expect(shown([Minute(30, 12, 100), rest, work, rest, rest, work, rest, work, rest, rest]).allSatisfy { !$0.needsAttention })
        #expect(shown(Array(repeating: Minute(33, 48, 100), count: 8)).allSatisfy { !$0.needsAttention && $0.label == nil && $0.minutesRemaining == nil })
    }

    @Test func aChargerThatCannotKeepUpIsReported() {
        let all = shown((0..<12).map { Minute(12, 22, 47 - $0 / 5) })
        #expect(!all[5].needsAttention && all[6].flow == .pluggedDraining && all[6].needsAttention)
        let last = all.last!
        #expect(last.needsAttention && last.forecast < 0 && BatteryText.time(last)?.hasSuffix("后耗尽") == true)
        #expect(PanelList.battery(last, use: nil).flow?.isShort == true && BlockFace.battery(last).tone == .alert)
        #expect(last.adapterWatts! < last.loadWatts!)
    }

    /// Red, "to empty" and the pale strip come and go together, and never with more supplied than used.
    @Test func itEndsEverywhereAtOnceWhenTheSupplyIsEnoughAgain() {
        let all = shown((0..<9).map { Minute(12, 22, 47 - $0 / 4) } + Array(repeating: Minute(30, 12, 45), count: 4))
        #expect(all[8].needsAttention && !all.last!.needsAttention)
        for status in all {
            let list = PanelList.battery(status, use: nil), face = BlockFace.battery(status)
            let signs = [status.needsAttention, list.flow?.isShort == true, face.tone == .alert, face.second != nil, BatteryText.time(status)?.hasSuffix("后耗尽") == true]
            #expect(Set(signs).count == 1)
            if status.needsAttention { #expect(status.adapterWatts! < status.loadWatts!) }
        }
    }

    @Test func timeToFullDoesNotFollowOneEstimate() {
        let minute = Minute(45, 14, 78)
        let all = shown(Array(repeating: minute, count: 5), toFull: [42, 41, 65535, 40, 160])
        #expect(all.map(\.minutesRemaining) == [42, 41, 41, 40, 40])
    }

    @Test func onBatteryItIsTheMeanAndNotTheMoment() {
        let all = shown([Minute(0, 10, 62), Minute(0, 10, 62, last: -60), Minute(0, 10, 61), Minute(0, 10, 61, last: -60)], plugged: false)
        // Before a whole update has gone by there is only one moment: nothing is foretold from it.
        #expect(all[0].minutesRemaining == nil && all[0].forecast == 0)
        #expect(Set(all.dropFirst().map(\.minutesRemaining)) == [69])
    }

    /// The system renews the figures when the percentage changes too, two seconds after the last time.
    @Test func anUpdateInBetweenDoesNotShortenTheAverage() {
        var history = PowerHistory()
        func add(_ seconds: Int, _ used: Double) {
            var new = reading(at: 0, (0, 0, 0, 0), Minute(0, 10, 60, last: -40), plugged: false, charges: false, toFull: 65535)
            new.updatedAt = 1000 + seconds
            new.battery = PowerTally(milliwattSeconds: Int(-used * 1000), seconds: seconds)
            history.add(new)
        }
        add(0, 0)
        add(2, 80)
        #expect(!history.trend.isMeasured)
        for minute in 1...3 { add(minute * 60, Double(minute) * 600) }
        add(182, 1880)
        #expect(abs(history.trend.battery! - -1800.0 / 180) < 0.2)
    }

    @Test func thePowersFromBeforeThePlugAreDropped() {
        var history = PowerHistory()
        let before = reading(at: 1, (0, -600, 0, 600), Minute(0, 10, 60), plugged: false, charges: false, toFull: 65535)
        history.add(before)
        var plugged = before
        plugged.externalConnected = true
        history.add(plugged)
        #expect(history.trend == PowerTrend())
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
