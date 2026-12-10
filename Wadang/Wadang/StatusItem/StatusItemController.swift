import AppKit
import ServiceManagement
import SwiftUI

/// A menu bar item that shows a card under it on click and a menu on right-click (or ⌃-click).
/// Each item (battery, clock) owns one and draws its own button.
@MainActor
final class StatusItemController: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// Called just before the card shows.
    var onOpen: () -> Void = {}
    /// Called once the card has gone, so its content can stop moving.
    var onClose: () -> Void = {}
    /// Escape inside the card; return `true` when the content handled it (the card stays open).
    var onEscape: () -> Bool = { false }
    /// How tall the card is now; a card that follows its content says so and calls `refit`.
    var cardHeight: () -> CGFloat = { Card.size.height }

    private let panel: CardPanel
    private let menu: () -> NSMenu
    private var outsideClickMonitor: Any?
    private var itemMoveObservers: [NSObjectProtocol] = []

    init(autosaveName: String, content: NSView, menu: @escaping () -> NSMenu) {
        panel = CardPanel(content: content)
        self.menu = menu
        super.init()
        item.autosaveName = autosaveName
        item.behavior = .removalAllowed
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.onEscape = { [weak self] in
            guard let self, !self.onEscape() else { return }
            self.close()
        }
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

    /// Resizes an open card to `cardHeight`, its top edge staying where it is.
    func refit() {
        if panel.isVisible { place() }
    }

    /// Top edge 6pt under the menu bar item, horizontally centred on it, kept on screen.
    private func place() {
        guard let buttonWindow = item.button?.window, let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let size = CGSize(width: Card.size.width, height: cardHeight())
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
        item.menu = menu()
        item.button?.performClick(nil)
        item.menu = nil
    }
}

/// The app menu shared by every item: the item's settings entry when it has one, login, updates,
/// then quit.
@MainActor
final class AppMenu: NSObject {
    private static let shared = AppMenu()
    /// Set once at launch; the menu is rebuilt on every open, so it always shows the current state.
    static var updater: Updater?

    /// `settings` is the title and the System Settings link of the item's own settings entry.
    static func make(settings: (title: String, url: String)?) -> NSMenu {
        let menu = NSMenu()
        if let settings {
            let entry = menu.addItem(withTitle: settings.title, action: #selector(openSettings(_:)), keyEquivalent: "")
            entry.target = shared
            entry.representedObject = settings.url
        }
        let login = menu.addItem(withTitle: "登录时打开", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = shared
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if let updater {
            if let release = updater.available {
                let item = menu.addItem(withTitle: "下载 \(release.version)…", action: #selector(downloadUpdate), keyEquivalent: "")
                item.target = shared
                item.badge = NSMenuItemBadge(string: "新版本")
            } else if updater.isChecking {
                menu.addItem(withTitle: "正在检查更新…", action: nil, keyEquivalent: "")
            } else {
                menu.addItem(withTitle: "检查更新…", action: #selector(checkForUpdates), keyEquivalent: "").target = shared
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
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
