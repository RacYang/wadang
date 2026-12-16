import CoreText
import Foundation

/// Text as outlines, so that a figure is as tall as it is meant to be, sits by its ink, and can be
/// cut from paper like everything else. Digits are the system font, wide and heavy; names are the
/// system font and, for Chinese, Hiragino Sans GB W6.
nonisolated enum Lettering {
    /// A run of text with its baseline at y 0 and its left end at x 0.
    struct Run: @unchecked Sendable {
        let path: CGPath
        /// How far the next thing starts, not the ink's width.
        let advance: CGFloat
        /// The ink.
        var box: CGRect { path.isEmpty ? .zero : path.boundingBoxOfPath }

        /// The ink's left end at `x`.
        func from(_ x: CGFloat, _ baseline: CGFloat) -> CGPath { path.moved(x - box.minX, baseline) }
        /// The ink's right end at `x`.
        func to(_ x: CGFloat, _ baseline: CGFloat) -> CGPath { path.moved(x - box.maxX, baseline) }
    }

    enum Anchor { case left, right }

    // MARK: figures

    /// A figure `height` tall.
    static func figure(_ text: String, height: CGFloat) -> Run { figure(text, height: height, width: 110, track: -1.2) }

    /// Narrower, for three digits where two fit.
    static func narrowFigure(_ text: String, height: CGFloat) -> Run {
        figure(text, height: height, width: 88, track: -80 / (height / digitHeight * 100))
    }

    /// `track` between letters, at size 100.
    private static func figure(_ text: String, height: CGFloat, width: CGFloat, track: CGFloat) -> Run {
        outline(text, size: height / digitHeight * 100, fonts: [system(weight: 720, width: width, optical: 28)], track: track)
    }

    /// An "8" at size 100.
    private static let digitHeight = outline("8", size: 100, fonts: [system(weight: 720, width: 110, optical: 28)], track: 0).box.height

    // MARK: names

    static func name(_ text: String, size: CGFloat, weight: CGFloat = 700, width: CGFloat = 100) -> Run {
        let latin = system(weight: weight, width: width, optical: 17), chinese = CTFontCreateWithName("HiraginoSansGB-W6" as CFString, em, nil)
        // Chinese and the rest are set apart by a point.
        let path = CGMutablePath()
        var x: CGFloat = 0, rest = Substring(text)
        while let first = rest.first {
            let part = rest.prefix { isChinese($0) == isChinese(first) }
            let run = isChinese(first) ? outline(String(part), size: size, fonts: [chinese], track: 0) : outline(String(part), size: size, fonts: [latin, chinese], track: 10 / size)
            path.addPath(run.path, transform: CGAffineTransform(translationX: x, y: 0))
            x += run.advance + 1
            rest = rest.dropFirst(part.count)
        }
        return Run(path: path, advance: x)
    }

    /// Shortened with an ellipsis to have its ink within `width`.
    static func name(_ text: String, size: CGFloat, weight: CGFloat = 700, within width: CGFloat) -> Run {
        let whole = name(text, size: size, weight: weight)
        guard whole.box.width > width else { return whole }
        var short = text
        while short.count > 1 {
            short.removeLast()
            let run = name(short.trimmingCharacters(in: .whitespaces) + "…", size: size, weight: weight)
            if run.box.width <= width { return run }
        }
        return whole
    }

    private static func isChinese(_ c: Character) -> Bool { (c.unicodeScalars.first?.value ?? 0) >= 0x3000 }

    // MARK: outlines

    /// Letters are taken at this size and scaled: at small sizes the system font sets itself wider.
    private static let em: CGFloat = 100

    private static func system(weight: CGFloat, width: CGFloat, optical: CGFloat) -> CTFont {
        func axis(_ name: String) -> NSNumber { NSNumber(value: name.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) }
        let base = CTFontCreateUIFontForLanguage(.system, em, nil)!
        let variation = [axis("wght"): weight, axis("wdth"): width, axis("opsz"): optical] as CFDictionary
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), [kCTFontVariationAttribute: variation] as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, em, nil)
    }

    /// Letter after letter by their own widths, each from the first font that has it. `track` is at `em`.
    private static func outline(_ text: String, size: CGFloat, fonts: [CTFont], track: CGFloat) -> Run {
        let path = CGMutablePath(), k = size / em
        var x: CGFloat = 0
        for character in text {
            let units = Array(String(character).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            let font = fonts.first { CTFontGetGlyphsForCharacters($0, units, &glyphs, units.count) } ?? {
                let other = CTFontCreateForString(fonts[0], String(character) as CFString, CFRange(location: 0, length: units.count))
                CTFontGetGlyphsForCharacters(other, units, &glyphs, units.count)
                return other
            }()
            // A pair of units is one letter: its second glyph is empty.
            guard let glyph = glyphs.first(where: { $0 != 0 }) else { continue }
            var advance = CGSize.zero, one = glyph
            CTFontGetAdvancesForGlyphs(font, .horizontal, &one, &advance, 1)
            if let shape = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(shape, transform: CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: k * x, ty: 0))
            }
            x += advance.width + track
        }
        return Run(path: path, advance: text.isEmpty ? 0 : k * (x - track))
    }
}
