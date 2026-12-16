import AppKit
import Observation

/// The one menu bar item: the time, right of it the little one, and left of it a mark for each thing
/// that wants a look. A click anywhere on it opens the panel right under it, a right-click (or ⌃-click)
/// its menu.
///
/// What the panel shows is the app's own setting (`ModuleChoice`). The item keeps the autosave
/// name of the battery item it grew from, so it stands where the user put that one. ⌘-dragging it
/// off the bar takes all of it away; opening the app again brings it back.
@MainActor
final class StatusItemController: NSObject {
    private let sources: Sources
    private let updater: Updater
    private let defaults: UserDefaults

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let view = MenuBarView(frame: .zero)
    private lazy var xiaoyuan = Xiaoyuan(bar: view.stage)
    private lazy var panel = PanelController(sources)
    private lazy var menu = AppMenu(controller: self, quota: sources.quota, updater: updater)
    private var chosen: [Module] {
        didSet {
            ModuleChoice.save(chosen, to: defaults)
            readWhatIsShown()
            close()
            report()
        }
    }
    private var reports = Reports()
    private var reportAgain: DispatchWorkItem?
    private var picture: MenuBarPicture?
    private var isDark: Bool?
    private var outsideClickMonitor: Any?
    private var systemObservers: [NSObjectProtocol] = []
    private var shownObservation: NSKeyValueObservation?

    init(sources: Sources, updater: Updater, defaults: UserDefaults = .standard) {
        (self.sources, self.updater, self.defaults) = (sources, updater, defaults)
        chosen = ModuleChoice.load(from: defaults)
        super.init()
        item.autosaveName = "battery"
        item.behavior = .removalAllowed
        if !ModuleChoice.isSaved(in: defaults) {
            // The first launch as one item: the battery item may have been hidden on its own.
            item.isVisible = true
            ModuleChoice.save(chosen, to: defaults)
        }
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageOnly
            view.frame = button.bounds
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
        }
        view.onPointer = { [weak self] isOn in
            guard let self, self.showsXiaoyuan else { return }
            self.xiaoyuan.act { $0.hover(isOn) }
        }
        view.onAppearance = { [weak self] in
            // For each copy of the menu bar the system puts the item into another appearance for a
            // moment and back, after every change of its picture. Only one that stays counts.
            Task { @MainActor in self?.appearanceMayHaveChanged() }
        }
        xiaoyuan.ground = { [weak self] in self?.ground ?? .init() }
        xiaoyuan.onChange = { [weak self] in self?.render() }
        panel.onEscape = { [weak self] in self?.close() }
        panel.onShow = { [weak self] in self?.seat() }
        panel.onPress = { [weak self] in self?.xiaoyuan.press($0) ?? false }
        panel.onPoint = { [weak self] in self?.xiaoyuan.point($0) }
        shownObservation = item.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.item.isVisible { self.close() }
                self.readWhatIsShown()
            }
        }
        readWhatIsShown()
        xiaoyuan.act(atOnce: true) { $0.know(false) }
        report(atOnce: true)
        watch()
        watchSystem()
    }

    // MARK: what is shown

    /// The modules turned on, in the menu's order.
    var modules: [Module] { ModuleChoice.shown(chosen, hasBattery: hasBattery) }
    var hasBattery: Bool { sources.battery.status != nil }
    /// Those of them there is something to see of.
    private var visible: [Module] { ModuleChoice.visible(modules, quotaIsAbsent: sources.quota.present.isEmpty) }
    /// With nothing but the clock on there is nothing for it to look after.
    private var showsXiaoyuan: Bool { modules != [.clock] }

    func toggle(_ module: Module) { chosen = ModuleChoice.toggled(chosen, module, hasBattery: hasBattery) }

    /// For opening the app again after the item was dragged off the menu bar.
    func showIfHidden() {
        if !item.isVisible { item.isVisible = true }
    }

    /// Not on the menu bar, nothing is read.
    private func readWhatIsShown() {
        func reads(_ module: Module) -> Bool { item.isVisible && modules.contains(module) }
        sources.quota.isActive = reads(.quota)
        sources.load.isActive = reads(.load)
        sources.network.isActive = reads(.network)
    }

    // MARK: what wants a look

    private func watch() {
        let hadBattery = hasBattery
        withObservationTracking {
            _ = (sources.battery.status, sources.clock.now, sources.clock.zone, sources.quota.ledger, sources.quota.settledAt, sources.quota.providers)
            _ = (sources.load.status, sources.network.status)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.hasBattery != hadBattery { self.readWhatIsShown() }
                self.report()
                self.watch()
            }
        }
    }

    private var tightest: QuotaBoard.Segment? {
        let now = Date.now
        return QuotaBoard.tightest(sources.board(at: now).segments, at: now)
    }

    /// Each block that wants a look, and in words why.
    private var troubles: [Block: String] {
        var troubles: [Block: String] = [:]
        if sources.network.status?.isOffline == true { troubles[.network] = "断网" }
        if let load = sources.load.status, load.needsAttention(load.shown) { troubles[.load] = load.shown == .cpu ? "CPU \(load.cpu)%" : "内存不足" }
        if let battery = sources.battery.status, battery.needsAttention { troubles[.battery] = battery.isUndersupplied ? "接着电仍在掉电" : "电量低" }
        if let segment = tightest, !segment.stale, let window = segment.window, window.needsAttention(at: .now) {
            troubles[.quota] = "\(segment.name) " + (window.isEmpty ? "额度用完" : "额度用得快")
        }
        return troubles
    }

    private func report(atOnce: Bool = false) {
        let shown = modules, on = Set(Block.allCases.filter { shown.contains($0.module) })
        reportAgain?.cancel()
        if let wait = reports.update(Set(troubles.keys), on: on, at: ProcessInfo.processInfo.systemUptime) {
            let again = DispatchWorkItem { [weak self] in self?.report() }
            reportAgain = again
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: again)
        }
        let battery = sources.battery.status, hour = Calendar.current.component(.hour, from: .now), isNight = hour >= 23 || hour < 6
        let isPlugged = on.contains(.battery) && battery?.connected == true, isShort = battery?.isUndersupplied == true
        let isKnown = on.contains {
            switch $0 {
            case .load: sources.load.status != nil
            case .network: sources.network.status != nil
            case .battery: battery != nil
            case .quota: !sources.quota.ledger.readings.isEmpty
            }
        }
        let stage = xiaoyuan.stage
        guard showsXiaoyuan, atOnce || Set(stage.troubles) != reports.shown || stage.isPlugged != isPlugged || stage.isShortOfPower != isShort
                || stage.isKnown != isKnown || stage.isNight != isNight || stage.place.time != MenuBarPicture.span(of: time) else { return render() }
        xiaoyuan.act(atOnce: atOnce) { stage in
            stage.turn(night: isNight)
            stage.know(isKnown)
            stage.shortOfPower(isShort)
            stage.plug(isPlugged)
            // What is over goes first, so that the room is there for what comes.
            for block in Stage.order where !reports.shown.contains(block) { stage.trouble(block, false) }
            for block in Stage.order where reports.shown.contains(block) { stage.trouble(block, true) }
        }
    }

    // MARK: the picture

    private var time: String? { modules.contains(.clock) ? ClockText.time(sources.clock.now, in: sources.clock.zone.resolved()) : nil }

    private func appearanceMayHaveChanged() {
        let isDark = item.button?.effectiveAppearance.isDark
        guard isDark != self.isDark else { return }
        self.isDark = isDark
        // The same picture in other colours.
        picture = nil
        xiaoyuan.redraw()
    }

    private func render() {
        guard let button = item.button else { return }
        let stage = xiaoyuan.stage, clock = sources.clock, shows = showsXiaoyuan
        // What it does in the panel changes nothing here.
        let stands = shows && !xiaoyuan.isPlaying && stage.spot == .bar
        let next = MenuBarPicture(time: time, room: shows ? xiaoyuan.room : nil, frame: stands ? stage.frame : nil,
                                  corner: stands ? CGPoint(x: stage.place.right, y: stage.place.middle) : .zero, isShortOfPower: stands && stage.isShortOfPower)
        view.origin = CGPoint(x: stage.place.right, y: stage.place.middle)
        view.isHidden = !shows
        if next != picture {
            button.image = next.image()
            if picture?.width != next.width { setWidth(next.width) }
            picture = next
        }
        let time = modules.contains(.clock) ? [ClockText.accessibility(clock.now, zone: clock.zone)] : []
        let troubles = troubles, said = Stage.order.filter(reports.shown.contains).compactMap { troubles[$0] }
        let state = shows ? (said.isEmpty ? ["没事"] : said) + (stage.isPlugged && !stage.isShortOfPower ? ["接着电"] : []) : []
        let label = (time + state).joined(separator: "，")
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
    }

    /// The item grows and shrinks on its left. Given a new length AppKit moves the right end, and the
    /// system puts it back only a frame or so later: the time would jump aside and back.
    private func setWidth(_ width: CGFloat) {
        let window = item.button?.window, right = window?.frame.maxX
        item.length = width
        guard picture != nil, let window, let right, window.frame.maxX != right else { return }
        window.setFrameOrigin(NSPoint(x: right - window.frame.width, y: window.frame.minY))
    }

    /// Redraw at once when the clock is set, the system zone changes, or the Mac wakes; the minute
    /// timer alone would be late after any of these. The quota is read again on wake.
    private func watchSystem() {
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor () -> Void) {
            systemObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in body() } })
        }
        let clock = sources.clock, quota = sources.quota
        watch(.default, .NSSystemClockDidChange) { clock.refresh() }
        watch(.default, .NSSystemTimeZoneDidChange) { clock.refresh() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
            clock.refresh()
            quota.refresh()
        }
    }

    // MARK: the little one's places

    /// The item on the screen; its right end stays where it is whatever its width.
    private var itemFrame: (frame: NSRect, screen: NSScreen)? {
        guard let button = item.button, let window = button.window, let screen = window.screen ?? NSScreen.main else { return nil }
        return (window.convertToScreen(button.convert(button.bounds, to: nil)), screen)
    }

    private var ground: Xiaoyuan.Ground {
        guard let (frame, screen) = itemFrame else { return .init() }
        let top = screen.frame.maxY
        // With the panel gone it still hops from where its seat was.
        var ground = Xiaoyuan.Ground(place: xiaoyuan.stage.place, area: frame.insetBy(dx: -40, dy: -10), screenTop: top, scale: screen.backingScaleFactor, isDark: item.button?.effectiveAppearance.isDark == true)
        (ground.place.right, ground.place.time) = (frame.maxX, MenuBarPicture.span(of: time))
        ground.place.middle = top - frame.midY
        guard let (corner, content, seat) = panel.shown else { return ground }
        let size = content.layout.size
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: corner.x + p.x, y: top - corner.y + p.y) }
        ground.area = ground.area.union(NSRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height))
        for place in content.layout.places { ground.place.windows[place.block] = point(CGPoint(x: place.box.midX, y: place.box.midY)) }
        if let seat { (ground.place.seat, ground.place.ledge) = (point(seat.middle), point(CGPoint(x: 0, y: seat.ledge)).y) }
        return ground
    }

    /// After each change in the panel: it comes down where there is a seat, and ducks while a list
    /// is open there.
    private func seat() {
        guard showsXiaoyuan, let (_, _, place) = panel.shown else { return }
        let hasSeat = place != nil, stage = xiaoyuan.stage, isDucked = panel.isInList
        guard stage.isOpen != hasSeat || stage.isDucked != (isDucked && hasSeat) || stage.place != ground.place else { return }
        xiaoyuan.act { stage in
            guard hasSeat else { return stage.goUp() }
            stage.comeDown()
            stage.duck(isDucked)
        }
    }

    // MARK: the panel

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            close()
            showMenu()
        } else {
            panel.isOpen ? close() : open()
        }
    }

    private func open() {
        guard let (frame, screen) = itemFrame, let bottom = item.button?.window?.frame.minY else { return }
        sources.battery.refresh()
        sources.clock.refresh()
        sources.clock.prepareCatalog()
        sources.quota.refresh(olderThan: QuotaMonitor.openGap)
        sources.network.isWatched = true
        panel.open(visible, under: NSPoint(x: frame.midX, y: bottom), on: screen)
        item.button?.highlight(true)
        // A real click on the menu bar item can also reach this global monitor, ahead of the
        // button's action; closing here would let `clicked` reopen the panel. The item handles its
        // own clicks, so they are left to it.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self else { return }
                if let itemFrame = self.item.button?.window?.frame, itemFrame.contains(location) { return }
                self.close()
            }
        }
    }

    private func close() {
        guard panel.isOpen else { return }
        panel.close()
        item.button?.highlight(false)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        sources.network.isWatched = false
        // Whatever is on by now: if it came down it goes back.
        if xiaoyuan.stage.isOpen { xiaoyuan.act { $0.goUp() } }
    }

    /// Lets the system place the menu as for any menu bar item: just below the bar, aligned with
    /// the item. The menu is attached only while it is open, so a left click still opens the panel.
    private func showMenu() {
        item.menu = menu.make()
        item.button?.performClick(nil)
        item.menu = nil
    }
}
