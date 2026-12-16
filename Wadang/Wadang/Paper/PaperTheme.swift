import AppKit

/// A flat colour, as `0xRRGGBB` in sRGB.
nonisolated struct PaperColor: Equatable, Hashable, Sendable {
    let hex: UInt32

    init(_ hex: UInt32) { self.hex = hex }

    var cg: CGColor { cg(alpha: 1) }
    func cg(alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// With `share` of white over it.
    func lit(_ share: CGFloat) -> PaperColor {
        func mix(_ shift: UInt32) -> UInt32 {
            let c = CGFloat(hex >> shift & 0xFF)
            return UInt32((c + (255 - c) * share).rounded()) << shift
        }
        return PaperColor(mix(16) | mix(8) | mix(0))
    }
}

/// The papers of the panel, light and dark.
nonisolated struct PaperTheme: Equatable, Sendable {
    /// The papers of one window: the eave its words are on, the bottom, the sheet in front, the one
    /// behind it.
    struct Window: Equatable, Sendable {
        let eave, floor, front, back: PaperColor
    }

    let isDark: Bool
    let shade, card, ink, dim: PaperColor
    /// Words on an eave.
    let on: PaperColor
    /// The slit a strip in a list comes out of.
    let track: PaperColor
    let load, network, battery, quota: Window
    /// Something wants a look.
    let alert: Window
    /// Not read, or read too long ago.
    let faint: Window

    static func of(dark: Bool) -> PaperTheme { dark ? .dark : .light }
    static func of(_ appearance: NSAppearance) -> PaperTheme { of(dark: appearance.isDark) }

    static let light = PaperTheme(
        isDark: false, shade: .init(0x3A2413), card: .init(0xF5EAD8), ink: .init(0x2E211A), dim: .init(0x6A5646),
        on: .init(0xFFF9F0), track: .init(0xE0D0B8),
        load: window(0x32486B, 0xE2E9EE, 0x6584AD, 0xAABFD6), network: window(0x305846, 0xE0EADF, 0x588F76, 0x264A3B),
        battery: window(0x7A580B, 0xF6EBCB, 0xA97B17, 0xDDBE6C), quota: window(0x5E3B5A, 0xF0E5ED, 0xA2729C, 0xCFAFC9),
        alert: window(0xAE2B06, 0xFADFD0, 0xDF5022, 0xF0A082), faint: window(0x776858, 0xEADFCD, 0xCDBDA6, 0xDACDB8))

    static let dark = PaperTheme(
        isDark: true, shade: .init(0x000000), card: .init(0x2A2522), ink: .init(0xF6E8D0), dim: .init(0xC0AA90),
        on: .init(0xFFF3DE), track: .init(0x463D37),
        load: window(0x405B80, 0x18202B, 0x7E9DC4, 0x54749C), network: window(0x376350, 0x16211C, 0x74AA8F, 0x2A4C3D),
        battery: window(0x75570F, 0x241E10, 0xCFA53F, 0x8A6B22), quota: window(0x69466A, 0x231A24, 0xB488B2, 0x7D577D),
        alert: window(0xC23C12, 0x2E140B, 0xFF7444, 0xA63A15), faint: window(0x5A5049, 0x1D1916, 0x6E635A, 0x4C443D))

    private static func window(_ eave: UInt32, _ floor: UInt32, _ front: UInt32, _ back: UInt32) -> Window {
        Window(eave: .init(eave), floor: .init(floor), front: .init(front), back: .init(back))
    }

    /// The colour that stands for one of the four on the card itself.
    func strip(_ window: Window) -> PaperColor { isDark ? window.front : window.eave }
}

nonisolated extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
