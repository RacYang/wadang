import AppKit

/// Keeps the little one's stage going and shows it: over its place in the menu bar item while it is
/// there, in a window of its own while it is out. What it will do in the next seconds is worked out at
/// once and handed to the system to play (`Reel`); nothing runs meanwhile but one timer for the next.
/// While nobody can see it there is none, and it stands still.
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

    private(set) var stage = Stage(seed: .random(in: .min ... .max))
    private let bar: XiaoyuanLayers
    private let outside = OutsideWindow()
    /// When the stage was as it is, and what plays since.
    private var stamp = CACurrentMediaTime()
    private var reel: Reel?
    private var timer: Timer?
    /// Readings too little different to break off a breath for.
    private var waiting: MacState?

    var ground: () -> Ground = { Ground() }
    /// After every change.
    var onChange: () -> Void = {}

    init(bar: XiaoyuanLayers) { self.bar = bar }

    /// Whether it needs room beside it in the menu bar for what it says.
    private(set) var isSaying = false
    /// Whether anybody can see it.
    var isInSight = true {
        didSet {
            guard isInSight != oldValue else { return }
            if isInSight { stamp = CACurrentMediaTime() } else { catchUp(wasInSight: true) }
            play(ground())
        }
    }

    /// What `change` does to it, from how it is now. `atOnce` skips the way there.
    func act(atOnce: Bool = false, _ change: (inout Stage) -> Void) {
        catchUp(wasInSight: isInSight)
        let ground = ground(), reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        stage.place = ground.place
        stage.isQuiet = ProcessInfo.processInfo.isLowPowerModeEnabled
        stage.isStill = atOnce || reduces || !isInSight
        if let waiting { stage.read(waiting) }
        waiting = nil
        change(&stage)
        stage.isStill = reduces
        play(ground)
        onChange()
    }

    /// Looks or places have changed, it has not.
    func redraw() { act { _ in } }

    /// New readings: what makes no difference to see until its next breath waits for that.
    func read(_ mac: MacState) {
        guard mac != waiting ?? stage.mac else { return }
        if timer != nil, stage.isLike(mac) { waiting = mac } else { act { $0.read(mac) } }
    }

    private func catchUp(wasInSight: Bool) {
        let now = CACurrentMediaTime()
        if wasInSight { stage.run(now - stamp) }
        stamp = now
    }

    private func play(_ ground: Ground) {
        timer?.invalidate()
        timer = nil
        let reel = isInSight ? Reel(of: stage) : Reel(standing: stage), isOut = stage.spot != .bar
        self.reel = reel
        if isOut { outside.cover(outside.isVisible ? ground.area.union(outside.frame) : ground.area, top: ground.screenTop) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let (home, other) = isOut ? (outside.stage, bar) : (bar, outside.stage)
        home.play(reel, from: stamp, ledge: stage.place.ledge, isDark: ground.isDark, scale: ground.scale)
        other.clear()
        CATransaction.commit()
        if !isOut, outside.isVisible { outside.orderOut(nil) }
        let wasSaying = isSaying
        isSaying = reel.isSaying
        if isSaying != wasSaying { onChange() }
        guard let next = reel.next else { return }
        let timer = Timer(timeInterval: max(0, stamp + next - CACurrentMediaTime()), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.goOn() } }
        timer.tolerance = Reel.spare / 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The next reel, from where this one ends.
    private func goOn() {
        guard let reel, let next = reel.next else { return }
        (stage, stamp) = (reel.end, stamp + next)
        if let waiting { return act { $0.read(waiting) } }
        catchUp(wasInSight: true)
        play(ground())
    }

    // MARK: the pointer

    /// A press at a point of the screen; false when it is not on it.
    func press(_ point: CGPoint) -> Bool {
        guard stage.spot == .panel || stage.spot == .list, stage.list != .zones else { return false }
        catchUp(wasInSight: isInSight)
        let face = stage.frame.face
        guard stage.spot == .list || point.y < stage.place.ledge, hypot(point.x - face.x, point.y - face.y) < face.size / 2 + 2 else { return false }
        act { $0.poke(min(1, max(-1, (point.x - face.x) / face.size * 2.6))) }
        return true
    }

    /// The pointer comes onto a window of the panel, or leaves them with nil.
    func point(at block: Block?) {
        if stage.spot == .panel || stage.spot == .between, stage.list == nil, block != stage.asked { act { $0.ask(block) } }
    }
}
