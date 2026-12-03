import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = BatteryMonitor()
    private let clock = ClockModel()
    private var battery: BatteryStatusItem?
    private var clockItem: ClockStatusItem?

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        monitor.start()
        clock.start()
        // A new item appears to the left of existing ones, so the clock starts left of the battery.
        battery = BatteryStatusItem(monitor: monitor)
        clockItem = ClockStatusItem(model: clock)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
