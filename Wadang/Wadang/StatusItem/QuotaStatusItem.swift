import AppKit
import SwiftUI

/// The AI quota item: an open ring in a part per provider shown (Claude, Codex, Antigravity, as
/// chosen in its menu), lit for what is left of each one's tightest quota; under it the card, the
/// same ring as a dial. A provider with nothing to show keeps its part, faint. Off the menu bar,
/// nothing is read.
@MainActor
final class QuotaStatusItem {
    private let monitor: QuotaMonitor
    private let controller: StatusItemController
    private var lastGlyph: QuotaGlyph?
    private var wakeObserver: NSObjectProtocol?

    init(monitor: QuotaMonitor) {
        self.monitor = monitor
        let visibility = CardVisibility()
        let state = QuotaCardState()
        controller = StatusItemController(
            kind: .quota,
            content: CardHostingView(rootView: QuotaPanel(monitor: monitor, visibility: visibility, state: state)),
            ownMenu: { AppMenu.quotaProviders(monitor) })
        controller.onOpen = { [visibility] in
            monitor.refresh(olderThan: QuotaMonitor.openGap)
            visibility.isShown = true
        }
        controller.onClose = { [visibility, state] in
            visibility.isShown = false
            state.reset()
        }
        controller.onEscape = { [state] in
            guard state.expanded != nil else { return false }
            state.close()
            return true
        }
        controller.onShownChange = { shown in monitor.isActive = shown }
        monitor.isActive = controller.isShown
        render()
        observe()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.monitor.refresh() }
            }
    }

    private func observe() {
        withObservationTracking {
            _ = monitor.ledger
            _ = monitor.settledAt
            _ = monitor.providers
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observe()
            }
        }
    }

    private func render() {
        let board = QuotaBoard(readings: monitor.ledger.readings, now: .now, providers: monitor.providers)
        guard let button = controller.item.button else { return }
        let glyph = QuotaGlyph(remaining: board.glyph)
        if glyph != lastGlyph {
            button.image = glyph.image()
            lastGlyph = glyph
        }
        button.setAccessibilityLabel(QuotaText.accessibility(board.segments))
    }
}
