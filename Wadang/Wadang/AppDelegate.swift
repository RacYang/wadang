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
    private let quota = QuotaMonitor()
    private var quotaItem: QuotaStatusItem?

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
        // Then the AI quota item, left of the clock.
        quotaItem = QuotaStatusItem(monitor: quota)
        quota.start()
        AppMenu.updater = updater
        updater.start()
    }

    /// Opening the app again from Finder or Launchpad with none of its items on the menu bar (all
    /// ⌘-dragged off) brings all three back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppMenu.showAllIfNoneShown()
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
