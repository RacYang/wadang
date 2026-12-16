import CoreGraphics

/// The four with a window in the panel, in the order of how much they are looked at.
nonisolated enum Block: Int, CaseIterable, Comparable, Sendable {
    case load, network, battery, quota

    static func < (a: Block, b: Block) -> Bool { a.rawValue < b.rawValue }

    var module: Module {
        switch self {
        case .load: .load
        case .network: .network
        case .battery: .battery
        case .quota: .quota
        }
    }
}

/// Where each block is: the first one shown is the big one on the left, the rest are on the right
/// from top to bottom under the time. It depends only on what is shown, never on a figure.
nonisolated struct PanelLayout: Equatable, Sendable {
    /// How a block is laid out: its figure's height and place, its name's size, and how far down the
    /// eave comes. Words are on the eave and nothing else moves there.
    enum Role: Sendable {
        case big, wide, small

        var figure: CGFloat { switch self { case .big: 62; case .wide: 40; case .small: 26 } }
        var left: CGFloat { self == .small ? 12 : 17 }
        var top: CGFloat { switch self { case .big: 17; case .wide: 14; case .small: 12 } }
        var name: CGFloat { switch self { case .big: 15; case .wide: 13; case .small: 12.5 } }
        var eave: CGFloat { switch self { case .big: 134; case .wide: 67; case .small: 63 } }
    }

    struct Place: Equatable, Sendable {
        let block: Block
        let box: CGRect
        let role: Role

        /// Where the eave's teeth start.
        var eave: CGFloat { box.minY + role.eave }
        /// The teeth's size, and how far down the lowest comes in those.
        var teeth: (size: CGFloat, reach: CGFloat) {
            switch block {
            case .load: (9, 1.75)
            case .network: (6, 1.02)
            case .battery: (5, 1)
            case .quota: (5, 1.5)
            }
        }

        /// The one scale all four share: 0 is the window's bottom, 1 the lowest the eave comes.
        /// Anything above nothing shows by at least 2 pt.
        func height(of level: Double) -> CGFloat { box.maxY - max(2, span * min(1, level)) }
        var span: CGFloat { box.height - role.eave - teeth.size * teeth.reach }
    }

    static let full = CGSize(width: 424, height: 288)
    private static let narrow: CGFloat = 224
    /// A lone time.
    private static let low: CGFloat = 96

    let places: [Place]
    let hasTime: Bool
    let size: CGSize

    init(_ blocks: [Block], hasTime: Bool) {
        self.hasTime = hasTime
        let blocks = blocks.sorted(), t: CGFloat = hasTime ? 40 : 0
        size = CGSize(width: blocks.count > 1 ? Self.full.width : Self.narrow, height: blocks.isEmpty ? Self.low : Self.full.height)
        func place(_ i: Int, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ role: Role) -> Place {
            Place(block: blocks[i], box: CGRect(x: x, y: y, width: w, height: h), role: role)
        }
        switch blocks.count {
        case 0: places = []
        case 1: places = [place(0, 10, 10 + t, 204, 268 - t, .big)]
        case 2: places = [place(0, 10, 10, 204, 268, .big), place(1, 222, 10 + t, 192, 268 - t, .wide)]
        case 3:
            places = [place(0, 10, 10, 204, 268, .big), place(1, 222, 10 + t, 192, 130 - t / 2, .wide),
                      place(2, 222, 148 + t / 2, 192, 130 - t / 2, .wide)]
        default:
            places = [place(0, 10, 10, 204, 268, .big), place(1, 222, 10 + t, 192, 157 - t, .wide),
                      place(2, 222, 178, 98, 100, .small), place(3, 328, 178, 86, 100, .small)]
        }
    }

    /// The panel with a list open: the big block stays and the list takes the rest; with one block
    /// or none it takes everything.
    var openSize: CGSize { CGSize(width: size.width, height: Self.full.height) }
    var keepsFirst: Bool { places.count > 1 }
    var list: CGRect {
        keepsFirst ? CGRect(x: 222, y: 10, width: 192, height: 268) : CGRect(x: 12, y: 10, width: 200, height: 268)
    }
    /// The time's left end and the city's right end; nil with no block, where the time is large.
    var timeLine: (left: CGFloat, right: CGFloat)? { places.isEmpty ? nil : keepsFirst ? (224, 412) : (12, 212) }
    /// Where a click opens the list of zones.
    var timeBox: CGRect {
        places.isEmpty ? CGRect(origin: .zero, size: size) : CGRect(x: keepsFirst ? 214 : 0, y: 0, width: keepsFirst ? 210 : 224, height: 48)
    }

    /// The window the little one looks out from behind: the first one under the time.
    var ledge: Place? { hasTime ? (keepsFirst ? places[1] : places.first) : nil }
}
