import AppKit
import ServiceManagement
import SwiftUI

/// The one menu bar item: every module shown in one picture (`MenuBarIcon`), a
/// click anywhere on it opens the panel right under it, a right-click (or ⌃-click) its menu.
///
/// Which of them show is the app's own setting (`ModuleChoice`). The item keeps the autosave
/// name of the battery item it grew from, so it stands where the user put that one. ⌘-dragging it
/// off the bar takes all of them away; opening the app again brings it back.
@MainActor
final class StatusItemController: NSObject {
    private let battery: BatteryMonitor
    /// What each app uses of the power and of the CPU.
    private let appPower = AppUseMonitor(.energy, floor: 0.05)
    private let appCPU = AppUseMonitor(.cpuTime, floor: 0)
    private let clock: ClockModel
    private let quota: QuotaMonitor
    private let load: LoadMonitor
    private let network: NetMonitor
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

    init(battery: BatteryMonitor, clock: ClockModel, quota: QuotaMonitor, load: LoadMonitor, network: NetMonitor, updater: Updater,
         defaults: UserDefaults = .standard) {
        (self.battery, self.clock, self.quota, self.updater) = (battery, clock, quota, updater)
        (self.load, self.network) = (load, network)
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
                self.readWhatIsShown()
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
    private func readWhatIsShown() {
        func reads(_ module: Module) -> Bool { item.isVisible && modules.contains(module) }
        quota.isActive = reads(.quota)
        load.isActive = reads(.load)
        network.isActive = reads(.network)
    }

    private func modulesChanged() {
        readWhatIsShown()
        panel.show(PanelView(modules: modules, state: state, battery: battery, appPower: appPower, appCPU: appCPU, clock: clock, quota: quota,
                             load: load, network: network))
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
            _ = load.status
            _ = network.status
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
        let now = Date.now
        var parts: [MenuBarIcon.Part] = [], spoken: [String] = []
        for module in modules {
            switch module {
            case .quota:
                let board = QuotaBoard(readings: quota.ledger.readings, now: now, providers: quota.providers)
                parts.append(.tile(.quota(board.segments, now: now)))
                spoken.append(QuotaText.accessibility(board.segments))
            case .network:
                parts.append(.tile(.network(network.status)))
                spoken.append(NetText.accessibility(network.status, withRoute: false))
            case .clock:
                parts.append(.time(ClockText.time(clock.now, in: clock.zone.resolved())))
                spoken.append(ClockText.accessibility(clock.now, zone: clock.zone))
            case .load:
                parts.append(.tile(.load(load.status)))
                spoken.append(LoadText.accessibility(load.status))
            case .battery:
                guard let status = battery.status else { continue }
                parts.append(.tile(.battery(status)))
                spoken.append(BatteryText.accessibility(status))
            }
        }
        let icon = MenuBarIcon(parts: parts)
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
        network.isWatched = true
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
        network.isWatched = false
        state.isShown = false
        // The next opening starts over, without playing the way back.
        state.reset()
    }

    /// Reading what each app uses costs a little, so it runs only while the circle where a click
    /// shows it is in the middle: the power for the battery, the CPU for the load.
    private func watchPanel() {
        let focus = withObservationTracking {
            state.isShown ? Arrangement(modules: modules, focus: state.focus).focus : nil
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchPanel() }
        }
        for (monitor, module) in [(appPower, Module.battery), (appCPU, .load)] where monitor.isRunning != (focus == module) {
            monitor.isRunning ? monitor.stop() : monitor.start()
        }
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
        let shown = controller.modules
        for module in Module.allCases where module != .battery || controller.hasBattery {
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
