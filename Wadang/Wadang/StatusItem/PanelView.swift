import AppKit
import SwiftUI

/// What the panel shows besides the readings, shared between the menu bar item (opening, Escape)
/// and the view.
@MainActor @Observable
final class PanelState {
    /// Something clicked open in the middle circle, or the zone list over the whole panel.
    enum Drill: Equatable {
        /// Where the power goes, and who is using the CPU.
        case use
        case cpu
        case parts(QuotaProvider)
        case zones
    }

    /// On screen: what draws, moves or samples stops when it goes away.
    var isShown = false
    /// The module brought to the middle; nil where the panel opens.
    private(set) var focus: Module?
    private(set) var drill: Drill?

    func bring(_ module: Module) { (focus, drill) = (module, nil) }
    func open(_ drill: Drill) { self.drill = drill }
    /// Back out of what was clicked open; false when nothing was.
    func back() -> Bool {
        guard drill != nil else { return false }
        drill = nil
        return true
    }
    func reset() { (focus, drill) = (nil, nil) }
}

/// The panel bound to the live models.
struct PanelView: View {
    let modules: [Module]
    let state: PanelState
    let battery: BatteryMonitor
    let appPower: AppUseMonitor
    let appCPU: AppUseMonitor
    let clock: ClockModel
    let quota: QuotaMonitor
    let load: LoadMonitor
    let network: NetMonitor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if !state.isShown {
            // The bare card: SwiftUI goes on laying out and drawing a window that is not on screen,
            // so bound to the models it would print every circle again at each reading.
            Color(nsColor: Palette.of(scheme).card)
                .frame(width: Arrangement(modules: modules).width, height: Arrangement.height)
        } else if state.drill == .zones {
            ZonePicker(clock: clock, width: Arrangement(modules: modules).width) { _ = state.back() }
        } else {
            // What is left of a quota moves with time, so it is worked out again every half minute.
            TimelineView(.animation(minimumInterval: 30)) { _ in
                let now = Date.now
                PanelContent(
                    arrangement: Arrangement(modules: modules, focus: state.focus), drill: state.drill,
                    battery: battery.status.map(BatteryGauge.init), use: use, load: LoadGauge(status: load.status), cpuUse: cpuUse,
                    network: NetGauge(status: network.status),
                    clock: ClockGauge(now: clock.now, zone: clock.zone),
                    board: QuotaBoard(readings: quota.ledger.readings, now: now, providers: quota.providers), now: now,
                    animates: !reduceMotion, act: act)
            }
        }
    }

    private var use: AppUse? {
        battery.status?.loadWatts.map { named(.watts, UseRing(load: $0, apps: appPower.apps, ticks: UseScale.ticks)) }
    }

    private var cpuUse: AppUse? {
        load.status.map { named(.percent, AppUse.cpuRing(percent: $0.cpu, apps: appCPU.apps, cores: ProcessInfo.processInfo.activeProcessorCount)) }
    }

    private func named(_ measure: AppUse.Measure, _ ring: UseRing) -> AppUse {
        AppUse(measure: measure, ring: ring, names: Dictionary(ring.runs.compactMap { run in run.group.map { ($0, AppLabel.name($0)) } },
                                                               uniquingKeysWith: { a, _ in a }))
    }

    private func act(_ action: PanelContent.Action) {
        switch action {
        case .bring(let module):
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { state.bring(module) }
        case .open(.zones): state.open(.zones)
        case .open(let drill): withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { state.open(drill) }
        case .back: withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { _ = state.back() }
        }
    }
}

/// The panel drawn from a snapshot, so every state can be rendered without live data: one circle
/// per module, the one in focus big and in front. Clicking a small one brings it to the middle.
struct PanelContent: View {
    enum Action: Equatable {
        case bring(Module)
        case open(PanelState.Drill)
        case back
    }

    let arrangement: Arrangement
    var drill: PanelState.Drill? = nil
    let battery: BatteryGauge?
    var use: AppUse? = nil
    let load: LoadGauge
    var cpuUse: AppUse? = nil
    let network: NetGauge
    let clock: ClockGauge
    let board: QuotaBoard
    let now: Date
    /// Whether the current moves.
    var animates = false
    /// For still renders: the moment of a pulse to draw, in seconds.
    var moment: Double? = nil
    var act: (Action) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Palette.of(scheme)
        ZStack(alignment: .topLeading) {
            Color(nsColor: palette.card)
            ForEach(arrangement.places, id: \.module) { place in
                circle(place, palette)
                    .position(x: place.x, y: Arrangement.height / 2)
                    .zIndex(Double(place.seat.depth))
            }
        }
        .frame(width: arrangement.width, height: Arrangement.height)
    }

    /// One module's circle: the seam, the rim, the face and what is printed on it. Changing seats
    /// the circle itself moves and grows while one print fades into the other.
    private func circle(_ place: Arrangement.Place, _ palette: Palette) -> some View {
        let r = place.seat.radius, rim = r + place.seat.rim, seam = r + place.seat.seam
        return ZStack {
            Circle().fill(Color(nsColor: palette.card))
                .frame(width: 2 * seam, height: 2 * seam)
                .opacity(place.seat.depth > 0 ? 1 : 0)
            Circle().fill(Color(nsColor: palette.ink))
                .frame(width: 2 * rim, height: 2 * rim)
                .shadow(color: .black.opacity(palette.shadow), radius: 4, y: 3)
                .shadow(color: .black.opacity(palette.shadow), radius: 0.5, y: 0.5)
            Circle().fill(Color(nsColor: palette.face)).frame(width: 2 * r, height: 2 * r)
            if place.seat == .center {
                center(place.module, palette)
                    .transition(.opacity.combined(with: .scale(scale: Seat.left.radius / Seat.center.radius)))
            } else {
                side(place, palette)
                    .id(place.seat)
                    .transition(.opacity.combined(with: .scale(scale: place.seat.front!.radius / r)))
            }
        }
        .frame(width: 2 * rim, height: 2 * rim)
    }

    /// A canvas over a circle with its origin at the circle's centre.
    private func canvas(_ seat: Seat, _ draw: @escaping (GraphicsContext) -> Void) -> some View {
        let side = 2 * (seat.radius + seat.rim)
        return Canvas { ctx, size in
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            draw(ctx)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    // MARK: on the sides

    private func side(_ place: Arrangement.Place, _ palette: Palette) -> some View {
        Button { act(.bring(place.module)) } label: {
            canvas(place.seat) { face(place.module, palette)?.draw($0, seat: place.seat, palette: palette) }
            .contentShape(Crescent(seat: place.seat))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(place.module))
    }

    private func face(_ module: Module, _ palette: Palette) -> SideDial? {
        switch module {
        case .quota: QuotaGauge(segments: board.segments, now: now).side(palette)
        case .network: network.side(palette)
        case .clock: clock.side(palette)
        case .load: load.side(palette)
        case .battery: battery?.side(palette)
        }
    }

    /// The part of a small circle the one in front leaves showing.
    private nonisolated struct Crescent: Shape {
        let seat: Seat

        func path(in rect: CGRect) -> Path {
            guard let front = seat.front else { return Path(ellipseIn: rect) }
            let r = front.radius + front.seam
            return Path(ellipseIn: rect)
                .subtracting(Path(ellipseIn: CGRect(x: rect.midX + seat.frontOffset - r, y: rect.midY - r, width: 2 * r, height: 2 * r)))
        }
    }

    // MARK: in the middle

    @ViewBuilder
    private func center(_ module: Module, _ palette: Palette) -> some View {
        switch module {
        case .battery: if let battery { batteryCenter(battery, palette) }
        case .clock: clockCenter(palette)
        case .quota: quotaCenter(palette)
        case .load: loadCenter(palette)
        case .network:
            canvas(.center) { network.drawCenter($0, palette: palette) }
                .accessibilityElement()
                .accessibilityLabel(spoken(.network))
        }
    }

    private func loadCenter(_ palette: Palette) -> some View {
        let shownUse = drill == .cpu ? cpuUse : nil
        return ZStack {
            if let shownUse {
                canvas(.center) { load.drawUse($0, shownUse, palette: palette) }.transition(.opacity)
                target(LoadGauge.nameFrame(.back), "返回负载", .back)
            } else {
                canvas(.center) { load.drawCenter($0, palette: palette) }.transition(.opacity)
                if cpuUse != nil { target(LoadGauge.nameFrame(.forward), "各应用占用的 CPU", .open(.cpu)) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(shownUse?.spoken ?? spoken(.load))
    }

    private func batteryCenter(_ gauge: BatteryGauge, _ palette: Palette) -> some View {
        let shownUse = drill == .use ? use : nil, face: BatteryGauge.Face = shownUse == nil ? .charge : .use
        return ZStack {
            ZStack {
                if let shownUse {
                    canvas(.center) { gauge.drawUse($0, shownUse, palette: palette) }.transition(.opacity)
                } else {
                    canvas(.center) { gauge.drawCharge($0, palette: palette) }.transition(.opacity)
                }
            }
            CurrentView(gauge: gauge, face: face, use: shownUse?.ring, animates: animates, moment: moment, palette: palette)
            if use != nil, let frame = gauge.useFrame(face) {
                target(frame, face == .charge ? "各应用用电" : "返回电量", face == .charge ? .open(.use) : .back)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(shownUse?.spoken ?? spoken(.battery))
    }

    private func clockCenter(_ palette: Palette) -> some View {
        ZStack {
            canvas(.center) { clock.drawCenter($0, palette: palette) }
            target(clock.cityFrame(), "时区：\(clock.city)\(clock.isFollowing ? "，跟随系统" : "")", .open(.zones))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken(.clock))
    }

    private func quotaCenter(_ palette: Palette) -> some View {
        let opened: (provider: QuotaProvider, segments: [QuotaBoard.Segment])? = {
            guard case .parts(let provider) = drill, let parts = board.parts[provider] else { return nil }
            return (provider, parts)
        }()
        let gauge = QuotaGauge(segments: opened?.segments ?? board.segments, now: now)
        return ZStack {
            canvas(.center) { gauge.drawCenter($0, back: opened?.provider.name, palette: palette) }
                .id(opened?.provider)
                .transition(.opacity)
            if let opened {
                target(QuotaGauge.backFrame(opened.provider.name), "返回", .back)
                ForEach(Array(gauge.figureFrames.enumerated()), id: \.offset) { target($1, "返回", .back).accessibilityHidden(true) }
            } else {
                ForEach(Array(zip(board.providers, gauge.figureFrames)), id: \.0) { provider, frame in
                    if board.expandable.contains(provider) {
                        target(frame, "\(provider.name) 的各个窗口", .open(.parts(provider)))
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(QuotaText.accessibility(opened?.segments ?? board.segments))
    }

    /// A click area over something printed on the big circle, a little larger than it.
    private func target(_ frame: CGRect, _ label: String, _ action: Action) -> some View {
        Button { act(action) } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .frame(width: frame.width + 12, height: frame.height + 8)
            .offset(x: frame.midX, y: frame.midY)
            .accessibilityLabel(label)
    }

    private func spoken(_ module: Module) -> String {
        switch module {
        case .battery: battery.map { BatteryText.accessibility($0.status) } ?? ""
        case .clock: "\(clock.city) \(clock.time)"
        case .load: LoadText.accessibility(load.status)
        case .network: NetText.accessibility(network.status, withRoute: true)
        case .quota: QuotaText.accessibility(board.segments)
        }
    }
}

/// The current over the battery gauge, redrawn while it moves; with Reduce Motion, or while the
/// panel is away, there is none.
private struct CurrentView: View {
    let gauge: BatteryGauge
    let face: BatteryGauge.Face
    let use: UseRing?
    let animates: Bool
    let moment: Double?
    let palette: Palette

    /// When each pulse set off, kept across frames so a change in watts only spaces out the pulses
    /// still to come and never restarts one on its way.
    @State private var schedule = Schedule()

    private final class Schedule {
        var pulses = PulseSchedule()
    }

    var body: some View {
        let side = 2 * (Seat.center.radius + Seat.center.rim)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animates)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let launches = launches(at: time)
            Canvas { ctx, size in
                ctx.translateBy(x: size.width / 2, y: size.height / 2)
                guard !launches.isEmpty else { return }
                gauge.drawCurrent(ctx, face, use: use, launches: launches, at: moment ?? time, palette: palette)
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func launches(at time: Double) -> [Double] {
        let interval = PanelRhythm(status: gauge.status).interval
        if moment != nil { return interval == nil ? [] : [0] }
        guard animates else { return [] }
        schedule.pulses.advance(to: time, interval: interval)
        return schedule.pulses.launches
    }
}
