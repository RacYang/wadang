import AppKit

/// The borderless window holding the panel. It can take key status (so Escape and the zone list's
/// search field work) without activating the app.
final class PanelWindow: NSPanel {
    var onEscape: (() -> Void)?

    /// What the panel's shadow falls on is not the panel: it lies in a window of its own behind this
    /// one, and clicks there go to whatever is under it.
    private let shadowWindow = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    private static let shadowReach: CGFloat = 44
    private var shadowLook: (size: CGSize, theme: PaperTheme, scale: CGFloat)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        for window in [self, shadowWindow] {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.level = .popUpMenu
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
        }
        hidesOnDeactivate = false
        shadowWindow.ignoresMouseEvents = true
        shadowWindow.contentView = NSView()
        shadowWindow.contentView?.wantsLayer = true
    }

    /// Puts the panel with its top left corner at `corner`, on the screen of that scale.
    func place(_ size: CGSize, at corner: NSPoint, theme: PaperTheme, scale: CGFloat) {
        let panel = NSRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
        setFrame(panel.insetBy(dx: -PanelCanvas.margin, dy: -PanelCanvas.margin), display: false)
        shadowWindow.setFrame(panel.insetBy(dx: -Self.shadowReach, dy: -Self.shadowReach), display: false)
        if shadowLook.map({ $0 != (size, theme, scale) }) ?? true {
            shadowLook = (size, theme, scale)
            let area = CGRect(origin: .zero, size: size).insetBy(dx: -Self.shadowReach, dy: -Self.shadowReach)
            shadowWindow.contentView?.layer?.contentsScale = scale
            shadowWindow.contentView?.layer?.contents = PanelCanvas.shadow(of: size, theme: theme, in: area, scale: scale)
        }
    }

    func open() {
        makeKeyAndOrderFront(nil)
        if shadowWindow.parent == nil { addChildWindow(shadowWindow, ordered: .below) }
    }

    func shut() {
        removeChildWindow(shadowWindow)
        shadowWindow.orderOut(nil)
        orderOut(nil)
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
