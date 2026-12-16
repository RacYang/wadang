import AppKit

/// The menu bar item standing still: the time on the right, and before it the little one with the
/// marks of what wants a look.
struct MenuBarPicture: Equatable {
    static let height: CGFloat = 22
    static let gap: CGFloat = 4
    /// Empty, on the left. macOS leaves 8 pt on either side of every item, and its own items on the
    /// right, the control center first, draw some 7 pt further in: without this the little one
    /// stands closer to its neighbour than the time does to the control center.
    static let lead: CGFloat = 8
    static var font: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }

    /// Nil with the clock off.
    var time: String?
    /// The little one's room; nil with nothing but the clock on.
    var room: CGFloat?
    /// Where the little one and the marks are, in the stage's coordinates; nil while it moves or is out.
    var frame: Stage.Frame?
    /// The right end of the little one's room and the middle of the bar, in the same.
    var corner = CGPoint.zero
    var isShortOfPower = false

    static func width(of time: String) -> CGFloat { (time as NSString).size(withAttributes: [.font: font]).width.rounded() }

    /// The time and the space before it.
    var tail: CGFloat { time.map { Self.width(of: $0) + (room == nil ? 0 : Self.gap) } ?? 0 }
    var width: CGFloat { Self.lead + (room ?? 0) + tail }

    func image() -> NSImage {
        let picture = self
        let image = NSImage(size: NSSize(width: width, height: Self.height), flipped: true) { _ in
            picture.draw()
            return true
        }
        // With only the time there is nothing in a colour of its own.
        image.isTemplate = room == nil
        return image
    }

    private func draw() {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if let time {
            // On a half point, where the digits' feet are sharp; their caps are centred to a quarter.
            let baseline = ((Self.height / 2 + Self.font.capHeight / 2) * 2).rounded() / 2
            (time as NSString).draw(at: NSPoint(x: width - Self.width(of: time), y: baseline - Self.font.ascender),
                                    withAttributes: [.font: Self.font, .foregroundColor: NSColor.labelColor])
        }
        guard let frame, frame.spot == .bar else { return }
        ctx.saveGState()
        ctx.translateBy(x: width - tail - corner.x, y: Self.height / 2 - corner.y)
        XiaoyuanLook.draw(frame, isShortOfPower: isShortOfPower, isDark: NSAppearance.currentDrawing().isDark, in: ctx)
        ctx.restoreGState()
    }
}
