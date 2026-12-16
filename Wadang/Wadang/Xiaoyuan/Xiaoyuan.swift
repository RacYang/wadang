import AppKit

/// Keeps the little one's stage going and shows it: in the menu bar item while it is there, in a
/// window of its own while it is out. Each change is worked out to its end and handed to the system
/// to play; nothing runs meanwhile but one timer for the end, and nothing at all when it is still.
@MainActor
final class Xiaoyuan {
    /// Where things are now; asked before each change.
    struct Ground {
        var place = Stage.Place()
        /// What it can be drawn over while it is out. On its way back it still needs what it had.
        var area = NSRect.zero
        var screenTop: CGFloat = 0
        var scale: CGFloat = 2
        var isDark = false
    }

    private(set) var stage = Stage()
    private let bar: XiaoyuanLayers
    private let outside = OutsideWindow()
    private var stamp = CACurrentMediaTime()
    private var ending: DispatchWorkItem?
    /// How it will be when what plays is over.
    private var end: Stage?
    private var strokes = Strokes()

    var ground: () -> Ground = { Ground() }
    /// After every change, and once more when it has come to rest.
    var onChange: () -> Void = {}

    init(bar: XiaoyuanLayers) { self.bar = bar }

    var isPlaying: Bool { end != nil }
    /// Its room in the menu bar: while it moves, all it needs on the way.
    private(set) var room: CGFloat = Stage.small

    /// What `change` does to it, from how it is now. `atOnce` skips the way there.
    func act(atOnce: Bool = false, _ change: (inout Stage) -> Void) {
        catchUp()
        let ground = ground(), reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        stage.place = ground.place
        stage.isStill = atOnce || reduces
        change(&stage)
        stage.isStill = reduces
        play(ground)
    }

    /// Looks or places have changed, it has not.
    func redraw() { act { _ in } }

    private func catchUp() {
        let now = CACurrentMediaTime()
        stage.run(now - stamp)
        stamp = now
    }

    private func play(_ ground: Ground) {
        ending?.cancel()
        let (frames, end) = stage.ahead(), moves = frames.count > 1, isOut = frames.contains { $0.spot != .bar }
        room = moves ? max(isPlaying ? room : stage.room, stage.room, end.room) : stage.room
        self.end = moves ? end : nil
        if isOut { outside.cover(outside.isVisible ? ground.area.union(outside.frame) : ground.area, top: ground.screenTop) } else if outside.isVisible { outside.orderOut(nil) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in isOut ? [bar, outside.stage] : [bar] {
            layer.play(frames, ledge: stage.place.ledge, isShortOfPower: stage.isShortOfPower, isDark: ground.isDark, scale: ground.scale)
        }
        // Standing still in the menu bar it is in the item's own picture.
        bar.root.isHidden = !moves
        onChange()
        CATransaction.commit()
        guard moves else { return }
        let ending = DispatchWorkItem { [weak self] in self?.rest() }
        self.ending = ending
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(frames.count) / Stage.framesPerSecond, execute: ending)
    }

    private func rest() {
        guard let end else { return }
        (stage, stamp, self.end) = (end, CACurrentMediaTime(), nil)
        room = stage.room
        if stage.spot == .bar {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.root.isHidden = true
            onChange()
            CATransaction.commit()
            outside.orderOut(nil)
        } else {
            onChange()
        }
    }

    // MARK: the pointer

    private func touches(_ point: CGPoint) -> Bool {
        let seat = stage.place.seat
        return stage.spot == .panel && !stage.isDucked && point.y < stage.place.ledge && hypot(point.x - seat.x, point.y - seat.y) < Stage.large / 2 + 2
    }

    /// A press at a point of the screen; false when it is not on it.
    func press(_ point: CGPoint) -> Bool {
        catchUp()
        guard touches(point) else { return false }
        act { $0.poke(min(1, max(-1, (point.x - $0.place.seat.x) / 16))) }
        return true
    }

    /// The pointer over the panel, or off it with nil.
    func point(_ point: CGPoint?) {
        guard stage.spot == .panel else { return }
        guard let point else { return act { $0.unwatch() } }
        if touches(point) {
            if let side = strokes.add(point.x, at: CACurrentMediaTime()) { act { $0.pet(side) } }
        } else {
            catchUp()
            if stage.glance(at: point) != nil { act { $0.watch(point) } }
        }
    }
}

/// Tells a hand going to and fro from one passing by: three turns, none more than 0.6 s after the last.
nonisolated struct Strokes: Sendable {
    private var x: CGFloat?
    private var way = 0.0
    private var turns = 0
    private var last: TimeInterval = 0

    /// The way the hand goes, -1 or 1, once it strokes.
    mutating func add(_ x: CGFloat, at time: TimeInterval) -> Double? {
        defer { self.x = x }
        if time - last > 0.6 { turns = 0 }
        guard let before = self.x, abs(x - before) > 0.4 else { return nil }
        let way: Double = x > before ? 1 : -1
        if way != self.way { (self.way, turns, last) = (way, turns + 1, time) }
        guard turns >= 3 else { return nil }
        turns = 2
        return way
    }
}
