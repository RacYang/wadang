import AppKit
import SwiftUI

/// The borderless window holding the panel's rounded card, light or dark with the system. It can
/// take key status (so Escape and the zone list's search field work) without activating the app.
final class CardPanel: NSPanel {
    static let cornerRadius: CGFloat = 26
    var onEscape: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
    }

    /// Puts `content` in the panel, in place of what was there.
    func show(_ content: some View) {
        contentView = CardHostingView(rootView: content.modifier(CardShape()))
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// The card's corners and hairline edge.
struct CardShape: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: CardPanel.cornerRadius, style: .continuous)
        content
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color(nsColor: Palette.of(scheme).edge), lineWidth: 0.5).allowsHitTesting(false) }
            .ignoresSafeArea()
    }
}

/// Content that takes the first click. The panel never makes the app active, so every click on it
/// is a first click: a SwiftUI button takes those, a tap gesture does not.
private final class CardHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
