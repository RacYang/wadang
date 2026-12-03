import AppKit
import SwiftUI

/// The clock item: the time in the chosen zone as bold tabular digits, and the dial card.
@MainActor
final class ClockStatusItem {
    private let model: ClockModel
    private let panelState = ClockPanelState()
    private let controller: StatusItemController
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    init(model: ClockModel) {
        self.model = model
        let panelState = panelState
        let visibility = CardVisibility()
        controller = StatusItemController(
            autosaveName: "clock",
            content: NSHostingView(rootView: ClockPanel(model: model, state: panelState, visibility: visibility)),
            menu: { AppMenu.make(settingsTitle: "日期与时间设置…", settingsURL: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") })
        controller.onOpen = { [weak self] in
            self?.model.refresh()
            self?.model.prepareCatalog()
            panelState.picking = false
            visibility.isShown = true
        }
        controller.onClose = { [visibility] in visibility.isShown = false }
        controller.onEscape = {
            guard panelState.picking else { return false }
            panelState.picking = false
            return true
        }
        controller.item.button?.font = Self.font
        render()
        observe()
        watchSystem()
    }

    private func observe() {
        withObservationTracking {
            _ = model.now
            _ = model.zone
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observe()
            }
        }
    }

    private func render() {
        guard let button = controller.item.button else { return }
        let shown = model.zone.resolved()
        button.title = ClockText.time(model.now, in: shown)
        button.setAccessibilityLabel(ClockText.accessibility(model.now, zone: model.zone))
    }

    /// Redraw at once when the clock is set, the system zone changes, or the Mac wakes; the minute
    /// timer alone would be late after any of these.
    private func watchSystem() {
        let local = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.model.refresh() }
        }
        observers = [
            (local, local.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main, using: refresh)),
            (local, local.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main, using: refresh)),
            (workspace, workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: refresh)),
        ]
    }
}

/// What the clock card is showing, shared between the item (open, Escape) and the view.
@MainActor
@Observable
final class ClockPanelState {
    var picking = false
}

/// The clock card bound to the live model: the dial, or the zone list on the same card.
struct ClockPanel: View {
    let model: ClockModel
    let state: ClockPanelState
    /// Each opening replays the day once.
    let visibility: CardVisibility
    @State private var query = ""
    @State private var catalog: ClockZoneCatalog?
    /// The day's replay, 0 while the card is away and run up to 1 as it opens.
    @State private var reveal = 0.0
    /// The moon and here fading in once the replay has arrived.
    @State private var settle = 0.0
    /// Counts replays, so a replay that was cut short does not fade things in during the next one.
    @State private var replays = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool

    var body: some View {
        Group {
            if state.picking, let catalog {
                picker(catalog)
            } else {
                ClockSunContent(now: model.now, zone: model.zone, reveal: reveal, settle: settle) {
                    catalog = model.currentCatalog()
                    query = ""
                    state.picking = true
                }
            }
        }
        .onChange(of: state.picking) { _, picking in
            if !picking { query = "" }
        }
        .onChange(of: visibility.isShown, initial: true) { _, open in
            if open { replay() } else { reset() }
        }
        .onChange(of: model.zone) {
            if visibility.isShown { replay() }
        }
    }

    /// Replays the day: the now line and the sun run from midnight to now, then the moon and here
    /// fade in where they are. With Reduce Motion everything is simply there.
    private func replay() {
        reset()
        guard !reduceMotion else {
            (reveal, settle) = (1, 1)
            return
        }
        let id = replays
        withAnimation(.timingCurve(0.37, 0, 0.63, 1, duration: 1.4)) {
            reveal = 1
        } completion: {
            guard id == replays, visibility.isShown else { return }
            withAnimation(.easeOut(duration: 0.3)) { settle = 1 }
        }
    }

    private func reset() {
        replays += 1
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { (reveal, settle) = (0, 0) }
    }

    private func picker(_ catalog: ClockZoneCatalog) -> some View {
        let results = catalog.search(query)
        return ClockPickerContent(
            now: model.now, zone: model.zone, results: results,
            showsFollowSystem: query.trimmingCharacters(in: .whitespaces).isEmpty,
            field: TextField("搜索城市", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .focused($searchFocused)
                .onSubmit {
                    if let choice = catalog.submitted(query) { pick(choice) }
                },
            onBack: { state.picking = false },
            onPick: pick)
        .onAppear { searchFocused = true }
        .onKeyPress(.escape) {
            state.picking = false
            return .handled
        }
    }

    private func pick(_ zone: ClockZone) {
        model.zone = zone
        state.picking = false
    }
}
