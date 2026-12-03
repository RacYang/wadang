import Foundation

/// Averages power readings over a sliding time window so the icon does not jitter.
nonisolated struct PowerAverager: Sendable {
    let window: TimeInterval
    private var samples: [(time: TimeInterval, battery: Double?, load: Double?, adapter: Double?)] = []

    init(window: TimeInterval = 10) {
        self.window = window
    }

    mutating func add(_ reading: BatteryReading, at time: TimeInterval) {
        samples.append((time, reading.batteryWatts, reading.systemLoadWatts, reading.adapterInWatts))
        samples.removeAll { time - $0.time > window }
    }

    /// Clears history, for example when the adapter is plugged or unplugged and old samples no longer apply.
    mutating func reset() {
        samples.removeAll()
    }

    var battery: Double? { mean(samples.compactMap(\.battery)) }
    var load: Double? { mean(samples.compactMap(\.load)) }
    var adapter: Double? { mean(samples.compactMap(\.adapter)) }

    private func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
