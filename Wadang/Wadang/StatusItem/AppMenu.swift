import AppKit
import ServiceManagement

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
