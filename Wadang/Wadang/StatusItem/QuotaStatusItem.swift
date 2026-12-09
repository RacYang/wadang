import AppKit
import SwiftUI

/// The AI quota item: a small dot matrix, one row of five per provider (Claude, Codex,
/// Antigravity), lit dots for what is left of its tightest quota; the card with every quota under it.
/// Takes no room when none of the three is installed and signed in. That is done with its width,
/// not `isVisible`, which macOS keeps as the user's own choice (⌘-dragging the item off the bar).
@MainActor
final class QuotaStatusItem {
    private let monitor: QuotaMonitor
    private let controller: StatusItemController
    private var lastGlyph: QuotaGlyph?
    private var wakeObserver: NSObjectProtocol?

    init(monitor: QuotaMonitor) {
        self.monitor = monitor
        let visibility = CardVisibility()
        controller = StatusItemController(
            autosaveName: "quota",
            content: NSHostingView(rootView: QuotaPanel(monitor: monitor, visibility: visibility)),
            menu: { AppMenu.make(settings: nil) })
        controller.onOpen = { [visibility] in
            monitor.refresh(olderThan: QuotaMonitor.openGap)
            visibility.isShown = true
        }
        controller.onClose = { [visibility] in visibility.isShown = false }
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
            _ = monitor.isLoading
            _ = monitor.settledAt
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
        let shown = monitor.isLoading || !board.lines.isEmpty
        controller.item.length = shown ? NSStatusItem.variableLength : 0
        guard let button = controller.item.button else { return }
        let glyph = QuotaGlyph(rows: board.glyph)
        if glyph != lastGlyph {
            button.image = glyph.image()
            lastGlyph = glyph
        }
        button.setAccessibilityLabel(QuotaText.accessibility(board.lines, now: now))
    }
}
