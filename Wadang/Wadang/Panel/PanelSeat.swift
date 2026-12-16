import CoreGraphics

/// Where the little one sits in the panel: behind the first window under the time, between the time
/// and the city. In the panel's coordinates.
nonisolated struct PanelSeat: Equatable, Sendable {
    var middle: CGPoint
    /// Nothing of it shows below.
    var ledge: CGFloat
}

nonisolated extension PanelContent {
    /// What it takes to sit down: its own width and a little air.
    private static let room: CGFloat = Stage.large + 4

    /// Nil where there is no room: without the time, with nothing but the time, or with a long city's
    /// name. Then it stays in the menu bar.
    var seat: PanelSeat? {
        let layout = layout
        guard let clock, let ledge = layout.ledge, let clear = PanelInk.clearing(clock, layout), clear.upperBound - clear.lowerBound >= Self.room else { return nil }
        // A battery's head stands above its window.
        let top = ledge.box.minY - (ledge.block == .battery ? 5 : 0)
        return PanelSeat(middle: CGPoint(x: (clear.lowerBound + clear.upperBound) / 2, y: top - 8.8), ledge: top - 0.4)
    }
}
