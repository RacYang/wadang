import AppKit

/// What the menu bar item has as its picture: the time, and the room right of it for what the little one
/// says and for itself. It is drawn over that (`MenuBarView`), so the picture changes only with the time.
struct MenuBarPicture: Equatable {
    static let height: CGFloat = 22
    /// Empty, on the left. macOS leaves 8 pt on either side of every item, and its own items on the
    /// right, the control center first, draw some 7 pt further in: without this the time stands
    /// closer to its neighbour than the little one does to the control center.
    static let lead: CGFloat = 8
    static var font: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }

    /// Nil with the clock off.
    var time: String?
    /// Not with nothing but the clock on.
    var hasXiaoyuan: Bool
    /// With the clock off the room for a mark is there only with one: there is no time to keep in place.
    var isSaying = false

    static func width(of time: String) -> CGFloat { (time as NSString).size(withAttributes: [.font: font]).width.rounded() }

    var width: CGFloat {
        Self.lead + (time.map(Self.width) ?? 0) + (hasXiaoyuan ? (time != nil || isSaying ? Stage.markRoom : 0) + Stage.small : 0)
    }

    func image() -> NSImage {
        let time = time
        let image = NSImage(size: NSSize(width: width, height: Self.height), flipped: true) { _ in
            // On a half point, where the digits' feet are sharp; their caps are centred to a quarter.
            let baseline = ((Self.height / 2 + Self.font.capHeight / 2) * 2).rounded() / 2
            (time as NSString?)?.draw(at: NSPoint(x: Self.lead, y: baseline - Self.font.ascender), withAttributes: [.font: Self.font, .foregroundColor: NSColor.labelColor])
            return true
        }
        // With only the time there is nothing in a colour of its own.
        image.isTemplate = !hasXiaoyuan
        return image
    }
}
