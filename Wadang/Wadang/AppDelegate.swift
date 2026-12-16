import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    private let battery = BatteryMonitor()
    private let quota = QuotaMonitor()
    private let load = LoadMonitor()
    private let network = NetMonitor()
    // Created at launch, after the settings have been brought over from the old sandbox container.
    private var clock: ClockModel!
    private var updater: Updater!
    private var statusItem: StatusItemController!

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        SandboxMigration.run(
            defaults: .standard,
            source: SandboxMigration.containerPreferences(bundleID: Bundle.main.bundleIdentifier ?? "app.racoo.Wadang"))
        clock = ClockModel()
        updater = Updater()
        battery.start()
        clock.start()
        statusItem = StatusItemController(sources: Sources(battery: battery, clock: clock, quota: quota, load: load, network: network), updater: updater)
        quota.start()
        updater.start()
    }

    /// Opening the app again from Finder or Launchpad after its item was ⌘-dragged off the menu bar
    /// brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem.showIfHidden()
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
