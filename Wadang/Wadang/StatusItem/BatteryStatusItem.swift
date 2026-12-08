import AppKit
import SwiftUI

/// The battery item: redraws the glyph when it changes and opens the dial card.
@MainActor
final class BatteryStatusItem {
    private let monitor: BatteryMonitor
    private let controller: StatusItemController
    private var lastIcon: BatteryIcon?

    init(monitor: BatteryMonitor, appPower: AppPowerMonitor) {
        self.monitor = monitor
        let visibility = CardVisibility()
        let mode = BatteryCardMode()
        controller = StatusItemController(
            autosaveName: "battery",
            content: NSHostingView(rootView: BatteryPanel(monitor: monitor, appPower: appPower, visibility: visibility, mode: mode)),
            menu: { AppMenu.make(settingsTitle: "电池设置…", settingsURL: "x-apple.systempreferences:com.apple.Battery-Settings.extension") })
        controller.onOpen = { [visibility] in
            monitor.refresh()
            appPower.start()
            visibility.isShown = true
        }
        controller.onClose = { [visibility] in
            visibility.isShown = false
            appPower.stop()
            // The next opening starts from the charge, without playing the turn back.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { mode.showsUse = false }
        }
        controller.onEscape = {
            guard mode.showsUse else { return false }
            mode.showsUse = false
            return true
        }
        render()
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = monitor.status
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observe()
            }
        }
    }

    private func render() {
        guard let button = controller.item.button else { return }
        guard let status = monitor.status else {
            button.image = nil
            button.title = "—"
            button.setAccessibilityLabel("电池")
            return
        }
        let icon = BatteryIcon(status: status)
        if icon != lastIcon {
            button.image = icon.image()
            lastIcon = icon
        }
        button.title = ""
        button.setAccessibilityLabel(BatteryText.accessibility(status))
    }
}
