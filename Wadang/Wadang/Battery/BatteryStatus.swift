import Foundation

/// What the menu bar and the panel show, derived from a reading and the trend of the last minutes.
nonisolated struct BatteryStatus: Equatable, Sendable {
    enum Flow: Equatable, Sendable {
        /// Plugged in, and the system charges the battery.
        case charging
        /// Plugged in, and the charge keeps going down though the system means to charge.
        case pluggedDraining
        /// Plugged in, and the system does not charge: the battery is full or held at a limit. It may
        /// then let the charge go down a few percent before it charges again.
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
        /// Plugged in, not full, and the system does not charge.
        case chargingPaused
    }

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
    /// Change in charge over the forecast window while it goes down, as a fraction of a full
    /// battery, at most down to empty; otherwise zero.
    var forecast: Double
    /// Minutes until full (charging) or empty (draining), when known.
    var minutesRemaining: Int?

    var level: Double { Double(percent) / 100 }
    var connected: Bool { flow != .onBattery }

    /// The charger cannot keep up.
    var isUndersupplied: Bool { flow == .pluggedDraining }
    /// Nearly empty, or still losing charge on the charger.
    var needsAttention: Bool { label == .lowBattery || isUndersupplied }

    /// `nil` on battery with nothing to report, while a burst of work takes more than the charger
    /// gives, and whenever the state depends on power readings that are missing.
    var label: Label? {
        if flow == .onBattery, percent <= Self.lowBatteryPercent { return .lowBattery }
        if flow == .pluggedDraining { return .insufficientPower }
        if lowPowerMode { return .lowPowerMode }
        guard connected else { return nil }
        if fullyCharged || (flow == .pluggedIdle && percent >= 100) { return .charged }
        guard let batteryWatts else { return nil }
        switch flow {
        case .charging: return batteryWatts <= 0 ? nil : batteryWatts < Self.slowChargingWatts ? .slowCharging : .charging
        case .pluggedIdle: return .chargingPaused
        case .pluggedDraining, .onBattery: return nil
        }
    }

    init(reading: BatteryReading, trend: PowerTrend, lowPowerMode: Bool) {
        percent = reading.percent
        batteryWatts = trend.battery
        loadWatts = trend.load
        adapterWatts = trend.adapter
        self.lowPowerMode = lowPowerMode
        fullyCharged = reading.externalConnected && reading.fullyCharged
        flow = !reading.externalConnected ? .onBattery : !reading.isCharging ? .pluggedIdle : trend.isFalling ? .pluggedDraining : .charging
        (forecast, minutesRemaining) = (0, nil)

        let watts = trend.battery ?? 0
        switch flow {
        case .charging:
            // Not while more goes out than in: it would contradict the two figures next to it.
            minutesRemaining = watts > 0 ? trend.minutesToFull : nil
        case .pluggedDraining, .onBattery:
            guard trend.isMeasured, watts < 0 else { break }
            if let full = reading.fullEnergyWh { forecast = max(watts * Self.forecastHours / full, -level) }
            minutesRemaining = reading.currentEnergyWh.map { Int(($0 / -watts * 60).rounded()) }
        case .pluggedIdle:
            break
        }
    }
}
