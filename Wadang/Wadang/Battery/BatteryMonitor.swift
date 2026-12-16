import Foundation
import Observation
import os

/// Looks at the battery every two seconds, for the plug and for the system's next update, and
/// publishes the derived status.
@MainActor
@Observable
final class BatteryMonitor {
    static let interval: TimeInterval = 2
    private static let log = Logger(subsystem: "app.racoo.Wadang", category: "battery")

    private(set) var reading: BatteryReading?
    private(set) var status: BatteryStatus?

    @ObservationIgnored private var history = PowerHistory()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var powerStateObserver: NSObjectProtocol?

    func start() {
        refresh()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.5
        // Common modes keep the readings live while the menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        guard let new = BatteryReader.read() else {
            reading = nil
            status = nil
            return
        }
        history.add(new)
        reading = new
        let next = BatteryStatus(reading: new, trend: history.trend, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        if next != status {
            status = next
            Self.log.debug("""
                \(next.percent)% flow=\(String(describing: next.flow)) battery=\(next.batteryWatts ?? .nan)W \
                load=\(next.loadWatts ?? .nan)W adapter=\(next.adapterWatts ?? .nan)W forecast=\(next.forecast)
                """)
        }
    }
}
