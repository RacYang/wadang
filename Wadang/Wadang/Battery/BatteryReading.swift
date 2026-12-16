import Foundation

/// Power added up once a second.
nonisolated struct PowerTally: Equatable, Sendable {
    var milliwattSeconds: Int
    var seconds: Int

    static func + (a: PowerTally, b: PowerTally) -> PowerTally {
        PowerTally(milliwattSeconds: a.milliwattSeconds + b.milliwattSeconds, seconds: a.seconds + b.seconds)
    }

    /// The mean in watts since an earlier tally.
    func mean(since earlier: PowerTally) -> Double? {
        let seconds = seconds - earlier.seconds
        return seconds > 0 ? Double(milliwattSeconds - earlier.milliwattSeconds) / Double(seconds) / 1000 : nil
    }
}

/// One snapshot of the battery and power path, in watts and fractions.
/// Built from AppleSmartBattery registry keys by `BatteryReading.parse`.
nonisolated struct BatteryReading: Equatable, Sendable {
    /// Charge shown to the user, 0...100, as the system reports it.
    var percent: Int
    /// Power into the battery in watts; negative while discharging. `nil` when the key is missing.
    var batteryWatts: Double?
    /// Whole-system load in watts.
    var systemLoadWatts: Double?
    /// Power drawn from the adapter in watts.
    var adapterInWatts: Double?
    var externalConnected: Bool
    var fullyCharged: Bool
    /// Energy the battery holds when full, in watt-hours.
    var fullEnergyWh: Double?
    /// Energy currently in the battery, in watt-hours.
    var currentEnergyWh: Double?
    /// System estimate of minutes until full; `nil` when the system has none.
    var systemMinutesToFull: Int?
    /// The system means to charge: it has not stopped at a charge limit, or because the battery is full.
    var isCharging = false
    /// When the system last renewed the figures, in its own seconds. It does so once a minute, and
    /// the powers above are those of that one moment.
    var updatedAt: Int?
    /// What the system has added up second by second since the Mac started; `nil` when it does not say.
    var battery: PowerTally?, load: PowerTally?, adapter: PowerTally?

    /// Registry keys `parse` reads. The reader fetches only these.
    static let registryKeys = [
        "CurrentCapacity", "ExternalConnected", "FullyCharged", "Voltage",
        "AppleRawCurrentCapacity", "AppleRawMaxCapacity", "AvgTimeToFull",
        "PowerTelemetryData", "BatteryData", "IsCharging", "UpdateTime",
    ]

    /// Parses registry values. Returns `nil` when not even the charge percentage is present.
    ///
    /// Power keys are reported as unsigned 64-bit values that wrap below zero while
    /// discharging, so they are read as `Int64`.
    static func parse(_ props: [String: Any]) -> BatteryReading? {
        guard let percent = int(props["CurrentCapacity"]) else { return nil }
        let telemetry = props["PowerTelemetryData"] as? [String: Any]
        let batteryData = props["BatteryData"] as? [String: Any]

        let millivolts = int(props["Voltage"]).map(Double.init)
        // macOS 27 keeps raw capacities only inside BatteryData; earlier releases also had them top level.
        let maxmAh = int(batteryData?["AppleRawMaxCapacity"] ?? props["AppleRawMaxCapacity"]).map(Double.init)
        let curmAh = int(batteryData?["AppleRawCurrentCapacity"] ?? props["AppleRawCurrentCapacity"]).map(Double.init)
        func wh(_ mAh: Double?) -> Double? {
            guard let mAh, let millivolts, mAh > 0, millivolts > 0 else { return nil }
            return mAh * millivolts / 1_000_000
        }

        let toFull = int(props["AvgTimeToFull"]).flatMap { $0 > 0 && $0 < 65535 ? $0 : nil }

        func tally(_ sum: String, _ count: String) -> PowerTally? {
            guard let sum = int(telemetry?[sum]), let count = int(telemetry?[count]) else { return nil }
            return PowerTally(milliwattSeconds: sum, seconds: count)
        }
        // Seconds of charging and of discharging are added up apart, the latter below zero.
        let into = tally("AccumulatedBatteryPower", "BatteryPowerAccumulatorCount")
        let out = tally("AccumulatedBatteryDischarge", "BatteryDischargeAccumulatorCount")

        return BatteryReading(
            percent: max(0, min(100, percent)),
            batteryWatts: milliwatts(batteryData?["BatteryPower"]),
            systemLoadWatts: milliwatts(telemetry?["SystemLoad"]),
            adapterInWatts: milliwatts(telemetry?["SystemPowerIn"]),
            externalConnected: bool(props["ExternalConnected"]),
            fullyCharged: bool(props["FullyCharged"]),
            fullEnergyWh: wh(maxmAh),
            currentEnergyWh: wh(curmAh),
            systemMinutesToFull: toFull,
            isCharging: bool(props["IsCharging"]),
            updatedAt: int(props["UpdateTime"]),
            battery: into.flatMap { into in out.map { into + $0 } },
            load: tally("AccumulatedSystemLoad", "SystemLoadAccumulatorCount"),
            adapter: tally("AccumulatedSystemPowerIn", "SystemPowerInAccumulatorCount")
        )
    }

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) }
    }

    private static func milliwatts(_ value: Any?) -> Double? {
        (value as? NSNumber).map { Double($0.int64Value) / 1000 }
    }

    private static func bool(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? false
    }
}
