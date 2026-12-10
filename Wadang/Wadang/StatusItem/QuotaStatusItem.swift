import AppKit
import SwiftUI

/// The AI quota item: a ladder per provider (Claude, Codex, Antigravity), lit for what is left of
/// its tightest quota; under it the card, a row per provider that opens to its parts. With none of
/// the three signed in it stays, faint, and its card keeps a blank row for each.
@MainActor
final class QuotaStatusItem {
    private let monitor: QuotaMonitor
    private let state: QuotaCardState
    private let controller: StatusItemController
    private var lastGlyph: QuotaGlyph?
    private var wakeObserver: NSObjectProtocol?

    init(monitor: QuotaMonitor) {
        self.monitor = monitor
        let visibility = CardVisibility()
        let state = QuotaCardState()
        self.state = state
        let content = CardHostingView(rootView: QuotaPanel(monitor: monitor, visibility: visibility, state: state))
        // The panel's frame sets the card's height, not the content's own size.
        content.sizingOptions = []
        controller = StatusItemController(
            autosaveName: "quota",
            content: content,
            menu: { AppMenu.make(settings: nil) })
        controller.onOpen = { [visibility] in
            monitor.refresh(olderThan: QuotaMonitor.openGap)
            visibility.isShown = true
        }
        controller.onClose = { [visibility, state] in
            visibility.isShown = false
            state.expanded = nil
        }
        controller.cardHeight = { [monitor, state] in
            QuotaBoard(readings: monitor.ledger.readings, now: .now, expanded: state.expanded).cardHeight
        }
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
            _ = state.expanded
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observe()
            }
        }
    }

    private func render() {
        let now = Date.now
        let board = QuotaBoard(readings: monitor.ledger.readings, now: now)
        guard let button = controller.item.button else { return }
        controller.refit()
        let glyph = QuotaGlyph(remaining: board.glyph)
        if glyph != lastGlyph {
            button.image = glyph.image()
            lastGlyph = glyph
        }
        button.setAccessibilityLabel(QuotaText.accessibility(board.lines, now: now))
    }
}
