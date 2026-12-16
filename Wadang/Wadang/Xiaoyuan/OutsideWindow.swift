import AppKit

/// A window over the menu bar item and the panel that only the little one is drawn in, for as long
/// as it is out of the menu bar. All clicks go through it.
final class OutsideWindow: NSPanel {
    let stage = XiaoyuanLayers(.outside)

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let view = FlippedView(), root = CALayer()
        root.isGeometryFlipped = true
        root.addSublayer(stage.root)
        view.layer = root
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        contentView = view
    }

    override var canBecomeKey: Bool { false }

    /// Over `area` of the screen whose top is at `top`.
    func cover(_ area: NSRect, top: CGFloat) {
        if frame != area { setFrame(area, display: false) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.place(origin: CGPoint(x: area.minX, y: top - area.maxY), at: .zero)
        CATransaction.commit()
        if !isVisible { orderFrontRegardless() }
    }
}

/// The system turns a view's own layer the way the view is.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
