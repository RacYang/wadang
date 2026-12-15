import AppKit
import ServiceManagement
import SwiftUI

/// The one menu bar item: the quota, the time and the battery in one picture (`MenuBarIcon`), a
/// click anywhere on it opens the panel right under it, a right-click (or ⌃-click) its menu.
///
/// Which of the three show is the app's own setting (`ModuleChoice`). The item keeps the autosave
/// name of the battery item it grew from, so it stands where the user put that one. ⌘-dragging it
/// off the bar takes all three away; opening the app again brings it back.
@MainActor
final class StatusItemController: NSObject {
    private let battery: BatteryMonitor
    private let appPower: AppPowerMonitor
    private let clock: ClockModel
    private let quota: QuotaMonitor
    private let updater: Updater
    private let defaults: UserDefaults

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let state = PanelState()
    private let panel = CardPanel()
    private lazy var menu = AppMenu(controller: self, quota: quota, updater: updater)
    private var chosen: [Module] {
        didSet {
            ModuleChoice.save(chosen, to: defaults)
            modulesChanged()
        }
    }
    private var lastIcon: MenuBarIcon?
    private var outsideClickMonitor: Any?
    private var itemMoveObservers: [NSObjectProtocol] = []
    private var systemObservers: [NSObjectProtocol] = []
    private var shownObservation: NSKeyValueObservation?

    init(battery: BatteryMonitor, appPower: AppPowerMonitor, clock: ClockModel, quota: QuotaMonitor, updater: Updater,
         defaults: UserDefaults = .standard) {
        (self.battery, self.appPower, self.clock, self.quota, self.updater) = (battery, appPower, clock, quota, updater)
        self.defaults = defaults
        chosen = ModuleChoice.load(from: defaults)
        super.init()
        item.autosaveName = "battery"
        item.behavior = .removalAllowed
        if !ModuleChoice.isSaved(in: defaults) {
            // The first launch as one item: the battery item may have been hidden on its own.
            item.isVisible = true
            ModuleChoice.save(chosen, to: defaults)
        }
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.onEscape = { [weak self] in
            guard let self, !self.state.back() else { return }
            self.close()
        }
        shownObservation = item.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.item.isVisible { self.close() }
                self.quota.isActive = self.readsQuota
            }
        }
        modulesChanged()
        watchIcon()
        watchPanel()
        watchSystem()
    }

    // MARK: what is shown

    /// The modules shown, left to right.
    var modules: [Module] { ModuleChoice.shown(chosen, hasBattery: hasBattery) }
    var hasBattery: Bool { battery.status != nil }

    func toggle(_ module: Module) { chosen = ModuleChoice.toggled(chosen, module, hasBattery: hasBattery) }

    /// For opening the app again after the item was dragged off the menu bar.
    func showIfHidden() {
        if !item.isVisible { item.isVisible = true }
    }

    /// Not on the menu bar, nothing is read.
    private var readsQuota: Bool { item.isVisible && modules.contains(.quota) }

    private func modulesChanged() {
        quota.isActive = readsQuota
        panel.show(PanelView(modules: modules, state: state, battery: battery, appPower: appPower, clock: clock, quota: quota))
        renderIcon()
        if panel.isVisible { place() }
    }

    // MARK: the icon

    private func watchIcon() {
        let hadBattery = hasBattery
        withObservationTracking {
            _ = battery.status
            _ = clock.now
            _ = clock.zone
            _ = quota.ledger
            _ = quota.settledAt
            _ = quota.providers
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.hasBattery == hadBattery ? self.renderIcon() : self.modulesChanged()
                self.watchIcon()
            }
        }
    }

    private func renderIcon() {
        guard let button = item.button else { return }
        let modules = modules, now = Date.now
        var icon = MenuBarIcon(), spoken: [String] = []
        if modules.contains(.quota) {
            let board = QuotaBoard(readings: quota.ledger.readings, now: now, providers: quota.providers)
            icon.quota = .init(segments: board.segments, now: now)
            spoken.append(QuotaText.accessibility(board.segments))
        }
        if modules.contains(.clock) {
            icon.time = ClockText.time(clock.now, in: clock.zone.resolved())
            spoken.append(ClockText.accessibility(clock.now, zone: clock.zone))
        }
        if modules.contains(.battery), let status = battery.status {
            icon.battery = .init(status: status)
            spoken.append(BatteryText.accessibility(status))
        }
        if icon != lastIcon {
            button.image = icon.image()
            lastIcon = icon
        }
        button.setAccessibilityLabel(spoken.joined(separator: "。"))
    }

    /// Redraw at once when the clock is set, the system zone changes, or the Mac wakes; the minute
    /// timer alone would be late after any of these. The quota is read again on wake.
    private func watchSystem() {
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor () -> Void) {
            systemObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in body() } })
        }
        let clock = clock, quota = quota
        watch(.default, .NSSystemClockDidChange) { clock.refresh() }
        watch(.default, .NSSystemTimeZoneDidChange) { clock.refresh() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
            clock.refresh()
            quota.refresh()
        }
    }

    // MARK: the panel

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            close()
            showMenu()
        } else {
            panel.isVisible ? close() : open()
        }
    }

    private func open() {
        battery.refresh()
        clock.refresh()
        clock.prepareCatalog()
        quota.refresh(olderThan: QuotaMonitor.openGap)
        state.isShown = true
        place()
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        // Keep the panel under the item when it moves or changes width while open.
        if let itemWindow = item.button?.window {
            itemMoveObservers = [NSWindow.didMoveNotification, NSWindow.didResizeNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: itemWindow, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.place() }
                }
            }
        }
        // A real click on the menu bar item can also reach this global monitor, ahead of the
        // button's action; closing here would let `clicked` reopen the panel. The item handles its
        // own clicks, so they are left to it.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self else { return }
                if let itemFrame = self.item.button?.window?.frame, itemFrame.contains(location) { return }
                self.close()
            }
        }
    }

    private func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        itemMoveObservers.forEach(NotificationCenter.default.removeObserver)
        itemMoveObservers = []
        state.isShown = false
        // The next opening starts over, without playing the way back.
        state.reset()
    }

    /// Reading what each app uses costs a little, so it runs only while the battery is in the
    /// middle, where a click shows it.
    private func watchPanel() {
        let reads = withObservationTracking {
            state.isShown && Arrangement(modules: modules, focus: state.focus).focus == .battery
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchPanel() }
        }
        if reads != appPower.isRunning { reads ? appPower.start() : appPower.stop() }
    }

    /// Top edge 6pt under the menu bar item, centred on it, kept on screen.
    private func place() {
        guard let buttonWindow = item.button?.window, let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let size = CGSize(width: Arrangement(modules: modules).width, height: Arrangement.height)
        let anchor = buttonWindow.frame, visible = screen.visibleFrame
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x, y: anchor.minY - 6 - size.height, width: size.width, height: size.height), display: true)
    }

    /// Lets the system place the menu as for any menu bar item: just below the bar, aligned with
    /// the item. The menu is attached only while it is open, so a left click still opens the panel.
    private func showMenu() {
        item.menu = menu.make()
        item.button?.performClick(nil)
        item.menu = nil
    }
}

/// The item's menu, rebuilt on each open so it always shows the current state: what is on the menu
/// bar; the battery's, the clock's and the quota's own entries; login, updates; quit.
@MainActor
final class AppMenu: NSObject {
    private unowned let controller: StatusItemController
    private let quota: QuotaMonitor
    private let updater: Updater

    init(controller: StatusItemController, quota: QuotaMonitor, updater: Updater) {
        (self.controller, self.quota, self.updater) = (controller, quota, updater)
    }

    func make() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "菜单栏显示"))
        let shown = controller.modules, listed: [Module] = [.battery, .clock, .quota]
        for module in listed where module != .battery || controller.hasBattery {
            let entry = menu.addItem(withTitle: module.title, action: #selector(toggleModule(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = module
            entry.state = shown.contains(module) ? .on : .off
            // The last one on the menu bar stays: its tick cannot be taken away.
            entry.isEnabled = shown != [module]
        }
        menu.addItem(.separator())
        if controller.hasBattery {
            menu.addItem(settings("电池设置…", url: "x-apple.systempreferences:com.apple.Battery-Settings.extension"))
        }
        menu.addItem(settings("日期与时间设置…", url: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension"))
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "额度显示"))
        for provider in QuotaProvider.allCases {
            let entry = menu.addItem(withTitle: provider.name, action: #selector(toggleProvider(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = provider
            entry.state = quota.providers.contains(provider) ? .on : .off
            entry.isEnabled = quota.providers != [provider]
        }
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "登录时打开", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if let release = updater.available {
            let item = menu.addItem(withTitle: "下载 \(release.version)…", action: #selector(downloadUpdate), keyEquivalent: "")
            item.target = self
            item.badge = NSMenuItemBadge(string: "新版本")
        } else if updater.isChecking {
            menu.addItem(withTitle: "正在检查更新…", action: nil, keyEquivalent: "").isEnabled = false
        } else {
            menu.addItem(withTitle: "检查更新…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// An entry opening a pane of System Settings.
    private func settings(_ title: String, url: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(openSettings(_:)), keyEquivalent: "")
        entry.target = self
        entry.representedObject = url
        return entry
    }

    @objc private func toggleModule(_ sender: NSMenuItem) {
        if let module = sender.representedObject as? Module { controller.toggle(module) }
    }

    @objc private func toggleProvider(_ sender: NSMenuItem) {
        if let provider = sender.representedObject as? QuotaProvider { quota.providers = QuotaChoice.toggled(quota.providers, provider) }
    }

    @objc private func openSettings(_ sender: NSMenuItem) {
        if let link = sender.representedObject as? String, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func checkForUpdates() {
        updater.checkNow()
    }

    @objc private func downloadUpdate() {
        if let release = updater.available { updater.download(release) }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSSound.beep()
        }
    }
}
