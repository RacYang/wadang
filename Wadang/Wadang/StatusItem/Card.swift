import SwiftUI

/// The dark card every menu bar item opens: one size and shape for all of them.
enum Card {
    static let size = CGSize(width: 300, height: 298)
    static let cornerRadius: CGFloat = 26
    static let background = Color(red: 10 / 255, green: 10 / 255, blue: 12 / 255)
}

/// Whether an item's card is on screen. The card's content is built once and kept while hidden,
/// so anything that animates reads this to stop when the card goes away.
@MainActor @Observable
final class CardVisibility {
    var isShown = false
}
