import AppKit
import Observation

/// What is read of the Mac and the quotas, for everything that shows it.
@MainActor
struct Sources {
    let battery: BatteryMonitor
    let clock: ClockModel
    let quota: QuotaMonitor
    let load: LoadMonitor
    let network: NetMonitor

    /// The quota's lines: of the providers that are there, or of all chosen when none is.
    func board(at now: Date) -> QuotaBoard {
        QuotaBoard(readings: quota.ledger.readings, now: now, providers: quota.present.isEmpty ? quota.providers : quota.present)
    }
}

/// Opens, feeds and closes the panel. It always opens on the same face; a click goes from a block to
/// its list and back. Closed, it reads nothing and draws nothing.
@MainActor
final class PanelController {
    private let sources: Sources
    private let appUse = AppUseMonitor()
    private let window = PanelWindow()
    private let view: PanelView
    /// The blocks stay as they were when the panel opened: none moves while it is being read.
    private var modules: [Module] = []
    private var opened: PanelList.Kind?
    /// Under what it hangs: the middle of its top edge, as the panel opened.
    private var anchor: (top: NSPoint, screen: NSScreen)?
    private var shrink: DispatchWorkItem?
    /// Which of the watches started still counts.
    private var watching = 0
    private(set) var isOpen = false

    /// After every change of what it shows.
    var onShow: () -> Void = {}
    /// Escape on the first face.
    var onEscape: () -> Void = {}
    /// A press on the panel, at a point of the screen; true when it was for someone else.
    var onPress: (CGPoint) -> Bool = { _ in false }
    /// The pointer over a block of the first face, or off them with nil.
    var onPoint: (Block?) -> Void = { _ in }

    /// Where the little one sits now; worked out once for each change of what is shown.
    private var seat: PanelSeat?

    /// The panel's top left corner on the screen, what is in it and the seat there; nil while it is closed.
    var shown: (corner: NSPoint, content: PanelContent, seat: PanelSeat?)? {
        guard isOpen, let content = view.content else { return nil }
        return (NSPoint(x: window.frame.minX + PanelCanvas.margin, y: window.frame.maxY - PanelCanvas.margin), content, seat)
    }
    /// What the open list is about.
    var list: Stage.List? {
        switch opened {
        case .load: .block(.load)
        case .battery: .block(.battery)
        case .quota, .provider: .block(.quota)
        case .zones: .zones
        case nil: nil
        }
    }

    init(_ sources: Sources) {
        self.sources = sources
        view = PanelView(clock: sources.clock)
        window.contentView = view
        window.onEscape = { [weak self] in
            guard let self else { return }
            self.opened == nil ? self.onEscape() : self.go(.back)
        }
        view.onRequest = { [weak self] in self?.go($0) }
        view.onPress = { [weak self] point in
            guard let self else { return false }
            return self.onPress(self.fromTop(point))
        }
        view.onPoint = { [weak self] point in
            guard let self, self.opened == nil else { return }
            self.onPoint(point.flatMap { point in self.view.content?.layout.places.first { $0.box.contains(point) }?.block })
        }
        view.onAppearance = { [weak self] in self?.refresh(moves: false) }
    }

    /// A point of the panel on the screen, y down from its top.
    private func fromTop(_ point: CGPoint) -> CGPoint {
        guard let corner = shown?.corner, let anchor else { return point }
        return CGPoint(x: corner.x + point.x, y: anchor.screen.frame.maxY - corner.y + point.y)
    }

    /// Right under the menu bar item, whose middle is at `x`.
    func open(_ modules: [Module], under top: NSPoint, on screen: NSScreen) {
        guard !isOpen else { return }
        (self.modules, opened, anchor, isOpen) = (modules, nil, (top, screen), true)
        refresh(moves: false)
        window.open()
        watch()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        window.shut()
        (opened, anchor) = (nil, nil)
        appUse.isRunning = false
    }

    private func go(_ request: PanelView.Request) {
        switch request {
        case .open(let kind): opened = kind
        case .back: opened = opened?.back
        }
        refresh()
        // A list reads other things.
        watch()
    }

    // MARK: what it shows

    private func watch() {
        watching += 1
        let turn = watching
        withObservationTracking {
            _ = (content(), listed())
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isOpen, self.watching == turn else { return }
                self.refresh()
                self.watch()
            }
        }
    }

    private func content() -> PanelContent {
        let now = Date.now
        return PanelContent(faces: Block.allCases.filter { modules.contains($0.module) }.map { block in
            switch block {
            case .load: .load(sources.load.status, use: appUse.use)
            case .network: .network(sources.network.status)
            case .battery: sources.battery.status.map(BlockFace.battery) ?? BlockFace(block: .battery, tone: .faint, name: "电池", spoken: "电池")
            case .quota: .quota(sources.board(at: now), now: now)
            }
        }, clock: modules.contains(.clock) ? ClockFace(sources.clock.now, zone: sources.clock.zone) : nil)
    }

    private func listed() -> PanelList? {
        let now = Date.now
        switch opened {
        case .load(let part): return sources.load.status.map { .load(part, $0, use: appUse.use) }
        case .battery: return sources.battery.status.map { .battery($0, use: appUse.use) }
        case .quota: return .quota(sources.board(at: now), now: now)
        case .provider(let provider): return .provider(provider, sources.board(at: now), now: now)
        case .zones, nil: return nil
        }
    }

    private func refresh(moves: Bool = true) {
        guard isOpen, let anchor else { return }
        // Reading every process costs a little: only while it is shown.
        appUse.isRunning = modules.contains(.load) || opened == .battery
        var list = listed()
        // What it was about is gone.
        while list == nil, opened != nil, opened != .zones {
            opened = opened?.back
            list = listed()
        }
        var content = content()
        if let list, let i = content.faces.firstIndex(where: { $0.block == list.block }) {
            // Its list is open: who is behind the figure is said there.
            (content.faces[i].leader, content.faces[i].opens) = (nil, nil)
        }
        let layout = content.layout, moves = moves && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        shrink?.cancel()
        // A lone time grows before its list comes and shrinks after it has gone.
        let size = opened == nil ? layout.size : layout.openSize, shown = view.canvas.bounds.size
        if moves, opened == nil, size.height < shown.height {
            let later = DispatchWorkItem { [weak self] in self?.place(size, anchor) }
            shrink = later
            DispatchQueue.main.asyncAfter(deadline: .now() + PanelCanvas.turn, execute: later)
        } else {
            place(size, anchor)
        }
        if view.content?.clock != content.clock || view.content?.layout != layout { seat = content.seat }
        view.show(content, opened: opened, list: list, scale: anchor.screen.backingScaleFactor, moves: moves)
        onShow()
    }

    /// The top edge 6 pt under the menu bar item, centred on it, kept on screen.
    private func place(_ size: CGSize, _ anchor: (top: NSPoint, screen: NSScreen)) {
        let visible = anchor.screen.visibleFrame
        let x = min(max(anchor.top.x - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        window.place(size, at: NSPoint(x: x.rounded(), y: anchor.top.y - 6), theme: view.theme, scale: anchor.screen.backingScaleFactor)
        view.layoutSubtreeIfNeeded()
    }
}
