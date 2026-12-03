import Foundation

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

    /// Registry keys `parse` reads. The reader fetches only these.
    static let registryKeys = [
        "CurrentCapacity", "ExternalConnected", "FullyCharged", "Voltage",
        "AppleRawCurrentCapacity", "AppleRawMaxCapacity", "AvgTimeToFull",
        "PowerTelemetryData", "BatteryData",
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

        return BatteryReading(
            percent: max(0, min(100, percent)),
            batteryWatts: milliwatts(batteryData?["BatteryPower"]),
            systemLoadWatts: milliwatts(telemetry?["SystemLoad"]),
            adapterInWatts: milliwatts(telemetry?["SystemPowerIn"]),
            externalConnected: bool(props["ExternalConnected"]),
            fullyCharged: bool(props["FullyCharged"]),
            fullEnergyWh: wh(maxmAh),
            currentEnergyWh: wh(curmAh),
            systemMinutesToFull: toFull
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
