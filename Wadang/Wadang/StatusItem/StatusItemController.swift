import AppKit
import ServiceManagement
import SwiftUI

/// The three items, in the order the menu lists them; the raw value is each item's autosave name,
/// under which macOS keeps its place and whether it is on the menu bar.
enum MenuBarItem: String, CaseIterable {
    case battery, clock, quota

    var title: String {
        switch self {
        case .battery: "电池"
        case .clock: "时钟"
        case .quota: "AI 额度"
        }
    }
}

/// A menu bar item that shows a card under it on click and a menu on right-click (or ⌃-click).
/// Each item (battery, clock, quota) owns one and draws its own button.
///
/// Whether it is on the menu bar is the status item's own `isVisible`, which macOS keeps under the
/// autosave name: the menu's "菜单栏显示" sets it, and ⌘-dragging the item off the bar clears it.
@MainActor
final class StatusItemController: NSObject {
    let kind: MenuBarItem
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// Called just before the card shows.
    var onOpen: () -> Void = {}
    /// Called once the card has gone, so its content can stop moving.
    var onClose: () -> Void = {}
    /// Escape inside the card; return `true` when the content handled it (the card stays open).
    var onEscape: () -> Bool = { false }
    /// Called when the item comes onto or goes off the menu bar, however that happened.
    var onShownChange: (Bool) -> Void = { _ in }

    private let panel: CardPanel
    /// The item's own entries in its menu, between the menu bar choice and the app's.
    private let ownMenu: () -> [NSMenuItem]
    private var outsideClickMonitor: Any?
    private var itemMoveObservers: [NSObjectProtocol] = []
    private var shownObservation: NSKeyValueObservation?

    init(kind: MenuBarItem, content: NSView, ownMenu: @escaping () -> [NSMenuItem]) {
        self.kind = kind
        panel = CardPanel(content: content)
        self.ownMenu = ownMenu
        super.init()
        item.autosaveName = kind.rawValue
        item.behavior = .removalAllowed
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.onEscape = { [weak self] in
            guard let self, !self.onEscape() else { return }
            self.close()
        }
        shownObservation = item.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
            let shown = item.isVisible
            Task { @MainActor in
                guard let self else { return }
                if !shown { self.close() }
                self.onShownChange(shown)
            }
        }
        AppMenu.register(self)
    }

    var isShown: Bool {
        get { item.isVisible }
        set { item.isVisible = newValue }
    }

    @objc private func toggle() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            close()
            showMenu()
        } else {
            panel.isVisible ? close() : open()
        }
    }

    private func open() {
        onOpen()
        place()
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        // A real click on the menu bar item can also reach this global monitor, ahead of the
        // button's action; closing here would let `toggle` reopen the panel. The item handles its
        // own clicks, so they are left to `toggle`.
        // Keep the card under its item when the item moves or changes width while open (another
        // item appears, the battery glyph grows).
        if let itemWindow = item.button?.window {
            itemMoveObservers = [NSWindow.didMoveNotification, NSWindow.didResizeNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: itemWindow, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.place() }
                }
            }
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self else { return }
                if let itemFrame = self.item.button?.window?.frame, itemFrame.contains(location) { return }
                self.close()
            }
        }
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        itemMoveObservers.forEach(NotificationCenter.default.removeObserver)
        itemMoveObservers = []
        onClose()
    }

    /// Top edge 6pt under the menu bar item, horizontally centred on it, kept on screen.
    private func place() {
        guard let buttonWindow = item.button?.window, let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let size = Card.size
        let anchor = buttonWindow.frame
        let visible = screen.visibleFrame
        var x = anchor.midX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let y = anchor.minY - 6 - size.height
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    /// Lets the system place the menu as for any menu bar item: just below the bar, aligned with
    /// the item. The menu is attached only while it is open, so a left click still opens the card.
    private func showMenu() {
        item.menu = AppMenu.make(own: ownMenu())
        item.button?.performClick(nil)
        item.menu = nil
    }
}

/// The menu every item shows, rebuilt on each open so it always shows the current state: which
/// items are on the menu bar; the item's own entries; login, updates; quit.
@MainActor
final class AppMenu: NSObject {
    private static let shared = AppMenu()
    /// Set once at launch.
    static var updater: Updater?
    private static var controllers: [MenuBarItem: StatusItemController] = [:]

    static func register(_ controller: StatusItemController) {
        controllers[controller.kind] = controller
    }

    /// Puts every item back on the menu bar; for reopening the app with none left on it.
    static func showAllIfNoneShown() {
        let all = controllers.values
        guard !all.isEmpty, !all.contains(where: \.isShown) else { return }
        all.forEach { $0.isShown = true }
    }

    static func make(own: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "菜单栏显示"))
        let shown = MenuBarItem.allCases.filter { controllers[$0]?.isShown == true }
        for kind in MenuBarItem.allCases {
            let entry = menu.addItem(withTitle: kind.title, action: #selector(toggleShown(_:)), keyEquivalent: "")
            entry.target = shared
            entry.representedObject = kind.rawValue
            entry.state = shown.contains(kind) ? .on : .off
            // The last item on the menu bar stays: its tick cannot be taken away.
            entry.isEnabled = shown != [kind]
        }
        if !own.isEmpty {
            menu.addItem(.separator())
            own.forEach(menu.addItem)
        }
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "登录时打开", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = shared
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if let updater {
            if let release = updater.available {
                let item = menu.addItem(withTitle: "下载 \(release.version)…", action: #selector(downloadUpdate), keyEquivalent: "")
                item.target = shared
                item.badge = NSMenuItemBadge(string: "新版本")
            } else if updater.isChecking {
                menu.addItem(withTitle: "正在检查更新…", action: nil, keyEquivalent: "").isEnabled = false
            } else {
                menu.addItem(withTitle: "检查更新…", action: #selector(checkForUpdates), keyEquivalent: "").target = shared
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// An entry opening a pane of System Settings.
    static func settings(_ title: String, url: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(openSettings(_:)), keyEquivalent: "")
        entry.target = shared
        entry.representedObject = url
        return entry
    }

    /// The quota item's own entries: which providers it shows, the last one fixed.
    static func quotaProviders(_ monitor: QuotaMonitor) -> [NSMenuItem] {
        var entries = [NSMenuItem.sectionHeader(title: "额度显示")]
        for provider in QuotaProvider.allCases {
            let entry = NSMenuItem(title: provider.name, action: #selector(toggleProvider(_:)), keyEquivalent: "")
            entry.target = shared
            entry.representedObject = (monitor, provider)
            entry.state = monitor.providers.contains(provider) ? .on : .off
            entry.isEnabled = monitor.providers != [provider]
            entries.append(entry)
        }
        return entries
    }

    @objc private func toggleShown(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = MenuBarItem(rawValue: raw),
              let controller = Self.controllers[kind] else { return }
        let shown = Self.controllers.values.filter(\.isShown)
        if controller.isShown, shown.count == 1 { return }
        controller.isShown.toggle()
    }

    @objc private func toggleProvider(_ sender: NSMenuItem) {
        guard let (monitor, provider) = sender.representedObject as? (QuotaMonitor, QuotaProvider) else { return }
        monitor.providers = QuotaChoice.toggled(monitor.providers, provider)
    }

    @objc private func openSettings(_ sender: NSMenuItem) {
        if let link = sender.representedObject as? String, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func checkForUpdates() {
        Self.updater?.checkNow()
    }

    @objc private func downloadUpdate() {
        if let updater = Self.updater, let release = updater.available { updater.download(release) }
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

/// Borderless panel holding the dark card with rounded corners. It can take key status (so Escape
/// and the clock's search field work) without activating the app.
final class CardPanel: NSPanel {
    var onEscape: (() -> Void)?

    init(content: NSView) {
        let size = Card.size
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        appearance = NSAppearance(named: .darkAqua)

        let card = NSView(frame: NSRect(origin: .zero, size: size))
        card.wantsLayer = true
        card.layer?.cornerRadius = Card.cornerRadius
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 0.5
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.09).cgColor
        content.frame = card.bounds
        content.autoresizingMask = [.width, .height]
        card.addSubview(content)
        contentView = card
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
