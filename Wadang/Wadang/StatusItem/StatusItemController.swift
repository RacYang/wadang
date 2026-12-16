import AppKit
import Observation

/// The one menu bar item: the time, right of it the little one, and between them what it says. A click anywhere on it opens the panel right under it, a right-click (or ⌃-click)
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
            look()
        }
    }
    private var reports = Reports()
    private var reportAgain: DispatchWorkItem?
    private var picture: MenuBarPicture?
    private var isDark: Bool?
    private var isLocked = false, isAsleep = false, isAway = false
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
        panel.onPoint = { [weak self] in self?.xiaoyuan.point(at: $0) }
        shownObservation = item.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.item.isVisible { self.close() }
                self.readWhatIsShown()
                self.look()
            }
        }
        readWhatIsShown()
        xiaoyuan.act(atOnce: true) { $0.know(false) }
        report(atOnce: true)
        watch()
        watchSystem()
        watchSight()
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
        let stage = xiaoyuan.stage, mac = macState(of: on), isKnown = !mac.known.isEmpty
        guard showsXiaoyuan else { return render() }
        guard atOnce || Set(stage.troubles) != reports.shown || stage.isKnown != isKnown || stage.place.hasClock != (time != nil) else {
            xiaoyuan.read(mac)
            return render()
        }
        xiaoyuan.act(atOnce: atOnce) { stage in
            stage.read(mac)
            stage.know(isKnown)
            // Of several at once the most urgent is told, and that is the last one.
            for block in Stage.order.reversed() where reports.shown.contains(block) { stage.trouble(block, true) }
            for block in Stage.order where !reports.shown.contains(block) { stage.trouble(block, false) }
        }
    }

    /// What the little one is told of the Mac: of the blocks `on`, as they were read last.
    private func macState(of on: Set<Block>) -> MacState {
        var mac = MacState()
        if on.contains(.load), let load = sources.load.status {
            mac.cpu = Double(load.cpu)
            mac.known.insert(.load)
        }
        if on.contains(.network), let network = sources.network.status {
            if case .online(_, let down, _) = network { mac.download = down.bytesPerSecond / 1e6 }
            mac.known.insert(.network)
        }
        if on.contains(.battery), let battery = sources.battery.status {
            (mac.charge, mac.isPlugged, mac.isCharging) = (Double(battery.percent), battery.connected, battery.flow == .charging)
            mac.isShortOfPower = battery.isUndersupplied
            mac.known.insert(.battery)
        }
        if on.contains(.quota), let segment = tightest, let window = segment.window {
            mac.quotaIsUsedUp = window.isEmpty
            if !segment.stale { mac.known.insert(.quota) }
        }
        return mac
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
        let next = MenuBarPicture(time: time, hasXiaoyuan: shows, isSaying: shows && time == nil && xiaoyuan.isSaying)
        view.origin = CGPoint(x: stage.place.right, y: stage.place.middle)
        view.isHidden = !shows
        if next != picture {
            button.image = next.image()
            if picture?.width != next.width { setWidth(next.width) }
            picture = next
        }
        let time = modules.contains(.clock) ? [ClockText.accessibility(clock.now, zone: clock.zone)] : []
        let troubles = troubles, said = Stage.order.filter(reports.shown.contains).compactMap { troubles[$0] }
        let mac = stage.mac, isBusy = mac.isBusy || (mac.download ?? 0) >= Vigor.downloadStarts
        let state = shows ? (said.isEmpty ? [isBusy ? "在忙" : "没事"] : said) + (mac.isPlugged && !mac.isShortOfPower ? ["接着电"] : []) : []
        let label = (time + state).joined(separator: "，")
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
    }

    /// With the clock off the item grows and shrinks, on its left. Given a new length AppKit moves the right end, and the
    /// system puts it back only a frame or so later: the little one would jump aside and back.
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
        let clock = sources.clock, quota = sources.quota, xiaoyuan = xiaoyuan
        watch(.default, .NSSystemClockDidChange) { clock.refresh() }
        watch(.default, .NSSystemTimeZoneDidChange) { clock.refresh() }
        watch(.default, .NSProcessInfoPowerStateDidChange) { xiaoyuan.redraw() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { xiaoyuan.redraw() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
            clock.refresh()
            quota.refresh()
        }
    }

    // MARK: whether anybody sees it

    /// The little one stands still, and nothing is drawn, while the screen is locked or off, another
    /// user is at it, or the menu bar is away because an app has the whole screen.
    private func watchSight() {
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any? = nil, _ body: @escaping @MainActor (StatusItemController) -> Void) {
            systemObservers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    body(self)
                    self.look()
                }
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter, system = DistributedNotificationCenter.default()
        watch(workspace, NSWorkspace.screensDidSleepNotification) { $0.isAsleep = true }
        watch(workspace, NSWorkspace.screensDidWakeNotification) { $0.isAsleep = false }
        watch(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.isAway = true }
        watch(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.isAway = false }
        watch(system, Notification.Name("com.apple.screenIsLocked")) { $0.isLocked = true }
        watch(system, Notification.Name("com.apple.screenIsUnlocked")) { $0.isLocked = false }
        watch(.default, NSWindow.didChangeOcclusionStateNotification) { _ in }
        look()
    }

    private func look() {
        let isOut = item.button?.window?.occlusionState.contains(.visible) != true && !panel.isOpen
        let isInSight = !isLocked && !isAsleep && !isAway && !isOut && item.isVisible && showsXiaoyuan
        if isInSight != xiaoyuan.isInSight { xiaoyuan.isInSight = isInSight }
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
        (ground.place.right, ground.place.hasClock) = (frame.maxX, time != nil)
        ground.place.middle = top - frame.midY
        guard let (corner, content, seat) = panel.shown else { return ground }
        let size = content.layout.size
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: corner.x + p.x, y: top - corner.y + p.y) }
        ground.area = ground.area.union(NSRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height))
        for place in content.layout.places { ground.place.windows[place.block] = point(CGPoint(x: place.box.midX, y: place.box.midY)) }
        // Between the title and the figure at the right.
        ground.place.listSeat = point(CGPoint(x: content.layout.list.minX + 129, y: content.layout.list.minY + 14))
        if let seat { (ground.place.seat, ground.place.ledge) = (point(seat.middle), point(CGPoint(x: 0, y: seat.ledge)).y) }
        return ground
    }

    /// After each change in the panel: it comes down where there is a seat, and goes along to a list.
    private func seat() {
        guard showsXiaoyuan, let (_, _, place) = panel.shown else { return }
        let hasSeat = place != nil, stage = xiaoyuan.stage, list = hasSeat ? panel.list : nil
        guard stage.isOpen != hasSeat || stage.list != list || stage.place != ground.place else { return }
        xiaoyuan.act { stage in
            guard hasSeat else { return stage.goUp() }
            stage.comeDown()
            if stage.list != nil, stage.list != list { stage.leave() }
            if let list { stage.enter(list) }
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
        look()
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
        look()
    }

    /// Lets the system place the menu as for any menu bar item: just below the bar, aligned with
    /// the item. The menu is attached only while it is open, so a left click still opens the panel.
    private func showMenu() {
        item.menu = menu.make()
        item.button?.performClick(nil)
        item.menu = nil
    }
}
