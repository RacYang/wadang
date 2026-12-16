import AppKit
import SwiftUI

/// The panel: its papers, where clicks on them go, what VoiceOver reads, and the zone list over the
/// right half while that is open.
final class PanelView: NSView {
    /// A click asks for a list, or for one step back.
    enum Request: Equatable { case open(PanelList.Kind), back }

    var onRequest: (Request) -> Void = { _ in }
    var onAppearance: () -> Void = {}
    /// A press, and whether it was taken before it reached a block; the pointer, or nil when it left.
    var onPress: (CGPoint) -> Bool = { _ in false }
    var onPoint: (CGPoint?) -> Void = { _ in }

    let canvas = PanelCanvas(frame: .zero)
    private let clock: ClockModel
    private var zones: NSView?
    private(set) var content: PanelContent?
    private var list: PanelList?
    private var opened: PanelList.Kind?
    /// What VoiceOver finds, made when it asks: with nobody asking a new reading costs nothing here.
    private var elements: [Any]?

    init(clock: ClockModel) {
        self.clock = clock
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(canvas)
        setAccessibilityRole(.group)
        setAccessibilityLabel("瓦当")
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The canvas only draws; all clicks outside the zone list come here.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return zones.map(hit.isDescendant(of:)) == true ? hit : self
    }

    override func layout() {
        super.layout()
        canvas.frame = CGRect(x: PanelCanvas.margin, y: PanelCanvas.margin, width: bounds.width - 2 * PanelCanvas.margin, height: bounds.height - 2 * PanelCanvas.margin)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearance()
    }

    var theme: PaperTheme { .of(effectiveAppearance) }

    /// `opened` is what the right half shows; `list` is nil for the list of zones.
    func show(_ content: PanelContent, opened: PanelList.Kind?, list: PanelList?, scale: CGFloat, moves: Bool) {
        let isAgain = content == self.content && list == self.list && opened == self.opened
        canvas.show(content, list: list, isCleared: opened == .zones, theme: theme, scale: scale, moves: moves)
        (self.content, self.list) = (content, list)
        if opened != self.opened || (opened == .zones && zones == nil) {
            self.opened = opened
            showZones(opened == .zones, in: content.layout.list, moves: moves)
        }
        if !isAgain { elements = nil }
    }

    private func showZones(_ shows: Bool, in box: CGRect, moves: Bool) {
        let duration = moves ? PanelCanvas.turn : 0
        if let leaving = zones {
            zones = nil
            // It must not take keys or clicks on its way out.
            window?.makeFirstResponder(nil)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                leaving.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated { leaving.removeFromSuperview() }
            }
        }
        guard shows else { return }
        let picker = ZoneHost(rootView: ZonePicker(clock: clock) { [weak self] in self?.onRequest(.back) })
        picker.sizingOptions = []
        picker.frame = box.insetBy(dx: -ZonePickerContent<EmptyView>.overhang, dy: 0).offsetBy(dx: PanelCanvas.margin, dy: PanelCanvas.margin)
        picker.alphaValue = duration > 0 ? 0 : 1
        addSubview(picker)
        zones = picker
        guard duration > 0 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            picker.animator().alphaValue = 1
        }
    }

    // MARK: clicks

    /// Where a click does something, the first that holds the point first.
    private var targets: [(box: CGRect, request: Request, label: String)] {
        guard let content else { return [] }
        let layout = content.layout, places = Array(zip(layout.places, content.faces.sorted { $0.block < $1.block }))
        func block(_ place: PanelLayout.Place, _ face: BlockFace) -> (CGRect, Request, String)? {
            face.opens.map { (place.box, .open($0), face.spoken) }
        }
        guard opened != nil else {
            let time = content.clock.map { (layout.timeBox, Request.open(.zones), "\($0.city) \($0.time)") }
            return places.compactMap(block) + [time].compactMap { $0 }
        }
        let stays = layout.keepsFirst ? places.prefix(1).compactMap(block) : []
        guard let list else { return stays }
        return stays + [(ListDrawing.back(in: layout.list), .back, "返回")]
            + ListDrawing(list, in: layout.list, theme: theme).links.map { ($0.box, .open($0.kind), "") }
    }

    private func point(_ event: NSEvent) -> CGPoint { canvas.convert(event.locationInWindow, from: nil) }

    override func mouseDown(with event: NSEvent) {
        let point = point(event)
        if onPress(point) { return }
        if let target = targets.first(where: { $0.box.contains(point) }) { onRequest(target.request) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { onPoint(point(event)) }
    override func mouseExited(with event: NSEvent) { onPoint(nil) }

    // MARK: VoiceOver

    override func accessibilityChildren() -> [Any]? {
        if elements == nil { elements = makeElements() }
        return elements
    }

    private func makeElements() -> [Any] {
        guard let content else { return [] }
        var elements: [NSAccessibilityElement] = []
        func add(_ box: CGRect, _ label: String, _ request: Request?) {
            let element = PanelElement()
            if let request {
                element.press = { [weak self] in
                    self?.onRequest(request)
                    return self != nil
                }
            }
            element.setAccessibilityRole(request == nil ? .staticText : .button)
            request == nil ? element.setAccessibilityValue(label) : element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(NSRect(x: box.minX + PanelCanvas.margin, y: bounds.height - PanelCanvas.margin - box.maxY, width: box.width, height: box.height))
            elements.append(element)
        }
        let targets = targets, layout = content.layout
        for (place, face) in zip(layout.places, content.faces.sorted(by: { $0.block < $1.block })) where opened == nil || (layout.keepsFirst && place == layout.places[0]) {
            add(place.box, face.spoken, targets.first { $0.box == place.box }?.request)
        }
        if opened == nil, let time = targets.first(where: { $0.request == .open(.zones) }) { add(time.box, time.label, time.request) }
        if let list {
            let drawing = ListDrawing(list, in: layout.list, theme: theme)
            add(ListDrawing.back(in: layout.list), "返回", .back)
            add(CGRect(x: layout.list.minX, y: layout.list.minY, width: layout.list.width, height: 30), list.spokenTitle, nil)
            for (box, row) in zip(drawing.rows, list.rows) { add(box, row.spoken, row.opens.map { .open($0) }) }
        }
        return elements + (zones.map { [$0] } ?? [])
    }
}

/// Something to press that VoiceOver finds; the system asks it on the main thread.
private nonisolated final class PanelElement: NSAccessibilityElement {
    var press: (@MainActor () -> Bool)?

    override func accessibilityPerformPress() -> Bool {
        let press = press
        return MainActor.assumeIsolated { press?() ?? false }
    }
}

/// The panel never makes the app active, so every click on it is a first click.
private final class ZoneHost: NSHostingView<ZonePicker> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
