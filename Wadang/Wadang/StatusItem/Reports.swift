import Foundation

/// When the menu bar shows a mark for something and when it takes it away again, so that a moment
/// without a network or a load going up and down does not make it jump. What was turned off goes at once.
nonisolated struct Reports: Equatable, Sendable {
    /// Without a network for so long before it is said: waking up takes a moment.
    static let offlineWait: TimeInterval = 3
    /// Gone for so long before the mark goes.
    static let overWait: TimeInterval = 10

    private(set) var shown: Set<Block> = []
    /// Since when each is other than shown.
    private var since: [Block: TimeInterval] = [:]

    /// Takes in what wants a look now, of the blocks `on`. Returns in how many seconds to come back
    /// even if nothing changes until then.
    mutating func update(_ now: Set<Block>, on: Set<Block>, at time: TimeInterval) -> TimeInterval? {
        var next: TimeInterval?
        for block in Block.allCases {
            let isShown = shown.contains(block), isThere = now.contains(block)
            guard on.contains(block), isShown != isThere else {
                since[block] = nil
                if !on.contains(block) { shown.remove(block) }
                continue
            }
            let wait = isThere ? (block == .network ? Self.offlineWait : 0) : Self.overWait
            let left = (since[block] ?? time) + wait - time
            guard left > 0 else {
                since[block] = nil
                if isThere { shown.insert(block) } else { shown.remove(block) }
                continue
            }
            since[block] = since[block] ?? time
            next = min(next ?? left, left)
        }
        return next
    }
}
