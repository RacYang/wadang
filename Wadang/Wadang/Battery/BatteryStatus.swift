import Foundation

/// What the icon and menu show, derived from a reading and averaged power.
nonisolated struct BatteryStatus: Equatable, Sendable {
    enum Flow: Equatable, Sendable {
        /// Plugged in, energy going into the battery.
        case charging
        /// Plugged in, battery still losing charge.
        case pluggedDraining
        /// Plugged in, battery neither charging nor draining.
        case pluggedIdle
        /// Running on battery.
        case onBattery
    }

    /// The one-line state shown above the percentage. Order of the cases is display priority.
    enum Label: Equatable, Sendable {
        /// On battery at or below `lowBatteryPercent`.
        case lowBattery
        /// Plugged in but the battery still drains: the charger cannot keep up.
        case insufficientPower
        case lowPowerMode
        case charged
        /// Charging with less than `slowChargingWatts` going into the battery.
        case slowCharging
        case charging
        /// Plugged in, not full, battery neither charging nor draining.
        case chargingPaused
    }

    static let idleThresholdWatts = 1.0
    static let slowChargingWatts = 5.0
    static let lowBatteryPercent = 10
    static let forecastHours = 0.5

    var percent: Int
    var flow: Flow
    /// Averaged battery power in watts, signed; `nil` when unavailable.
    var batteryWatts: Double?
    var loadWatts: Double?
    var adapterWatts: Double?
    var lowPowerMode: Bool
    var fullyCharged: Bool
    /// Change in charge over the forecast window, as a fraction of a full battery, clamped
    /// so that `level + forecast` stays within 0...1. Zero when there is no meaningful flow.
    var forecast: Double
    /// Minutes until full (charging) or empty (draining), when known.
    var minutesRemaining: Int?

    var level: Double { Double(percent) / 100 }
    var connected: Bool { flow != .onBattery }

    /// The charger cannot keep up.
    var isUndersupplied: Bool { flow == .pluggedDraining }
    /// Nearly empty, or still losing charge on the charger.
    var needsAttention: Bool { label == .lowBattery || isUndersupplied }

    /// `nil` on battery with nothing to report, and whenever the state depends on power
    /// readings that are missing.
    var label: Label? {
        if flow == .onBattery, percent <= Self.lowBatteryPercent { return .lowBattery }
        if flow == .pluggedDraining { return .insufficientPower }
        if lowPowerMode { return .lowPowerMode }
        guard connected else { return nil }
        if fullyCharged || (flow == .pluggedIdle && percent >= 100) { return .charged }
        guard let batteryWatts else { return nil }
        switch flow {
        case .charging: return batteryWatts < Self.slowChargingWatts ? .slowCharging : .charging
        case .pluggedIdle: return .chargingPaused
        case .pluggedDraining, .onBattery: return nil
        }
    }

    init(reading: BatteryReading, averagedBatteryWatts: Double?, averagedLoad: Double?,
         averagedAdapter: Double?, lowPowerMode: Bool) {
        percent = reading.percent
        batteryWatts = averagedBatteryWatts
        loadWatts = averagedLoad
        adapterWatts = averagedAdapter
        self.lowPowerMode = lowPowerMode
        fullyCharged = reading.externalConnected && reading.fullyCharged

        let watts = averagedBatteryWatts ?? 0
        let moving = abs(watts) >= Self.idleThresholdWatts
        if reading.externalConnected {
            flow = !moving ? .pluggedIdle : (watts > 0 ? .charging : .pluggedDraining)
        } else {
            flow = .onBattery
        }

        let level = Double(reading.percent) / 100
        if moving, let full = reading.fullEnergyWh, full > 0 {
            let delta = watts * Self.forecastHours / full
            forecast = min(max(delta, -level), 1 - level)
        } else {
            forecast = 0
        }

        minutesRemaining = Self.minutes(reading: reading, watts: watts, moving: moving, flow: flow)
    }

    private static func minutes(reading: BatteryReading, watts: Double, moving: Bool, flow: Flow) -> Int? {
        switch flow {
        case .charging:
            if let system = reading.systemMinutesToFull { return system }
            guard let full = reading.fullEnergyWh, let current = reading.currentEnergyWh else { return nil }
            return Int((max(0, full - current) / watts * 60).rounded())
        case .pluggedDraining, .onBattery:
            guard moving, watts < 0, let current = reading.currentEnergyWh else { return nil }
            return Int((current / -watts * 60).rounded())
        case .pluggedIdle:
            return nil
        }
    }
}
