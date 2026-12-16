import AppKit

/// What the menu bar item shows besides its picture: the little one while it moves. It also says when
/// the pointer is on the item. Clicks go to the button under it.
final class MenuBarView: NSView {
    let stage = XiaoyuanLayers(.bar)
    var onPointer: (Bool) -> Void = { _ in }
    var onAppearance: () -> Void = {}
    /// From the item's right end to the end of the little one's room: the time and the space before it.
    var tail: CGFloat = 0 { didSet { if tail != oldValue { needsLayout = true } } }
    /// The stage's right end and middle.
    var origin = CGPoint.zero { didSet { if origin != oldValue { needsLayout = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        root.isGeometryFlipped = true
        stage.root.isHidden = true
        root.addSublayer(stage.root)
        layer = root
        wantsLayer = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.place(origin: origin, at: CGPoint(x: bounds.maxX - tail, y: bounds.midY))
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onPointer(true) }
    override func mouseExited(with event: NSEvent) { onPointer(false) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearance()
    }
}
