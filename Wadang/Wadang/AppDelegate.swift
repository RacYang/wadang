import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = BatteryMonitor()
    private let appPower = AppPowerMonitor()
    // Created at launch, after the settings have been brought over from the old sandbox container.
    private var clock: ClockModel!
    private var updater: Updater!
    private var battery: BatteryStatusItem?
    private var clockItem: ClockStatusItem?

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        SandboxMigration.run(
            defaults: .standard,
            source: SandboxMigration.containerPreferences(bundleID: Bundle.main.bundleIdentifier ?? "app.racoo.Wadang"))
        clock = ClockModel()
        updater = Updater()
        monitor.start()
        clock.start()
        // A new item appears to the left of existing ones, so the clock starts left of the battery.
        battery = BatteryStatusItem(monitor: monitor, appPower: appPower)
        clockItem = ClockStatusItem(model: clock)
        AppMenu.updater = updater
        updater.start()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
