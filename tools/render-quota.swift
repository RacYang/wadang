// Renders the AI quota card in its states and the menu bar glyph to build/render/quota.png.
// Build: see tools/render-quota.sh
import AppKit
import SwiftUI

/// 2026-12-08 18:33 in Los Angeles, the moment of the design's readings.
let evening = Date(timeIntervalSince1970: 1_796_783_580)
let h5 = QuotaWindow.fiveHours, week = QuotaWindow.week

func win(_ length: TimeInterval, _ left: Double, resetIn: TimeInterval?, at now: Date = evening) -> QuotaWindow {
    QuotaWindow(length: length, remaining: left, resetsAt: resetIn.map { now.addingTimeInterval($0) })
}
func pool(_ name: String, _ windows: QuotaWindow...) -> QuotaPool { QuotaPool(name: name, windows: windows) }
func reading(_ provider: QuotaProvider, own: QuotaPool?, parts: [QuotaPool] = [], readAt: Date = evening) -> QuotaReading {
    QuotaReading(quota: ProviderQuota(provider: provider, own: own, parts: parts), readAt: readAt)
}

/// The readings the design was drawn with.
let design: [QuotaProvider: QuotaReading] = [
    .claude: reading(.claude, own: pool("Claude", win(h5, 0.90, resetIn: 7020), win(week, 0.89, resetIn: 397_620)),
                     parts: [pool("Fable", win(week, 1, resetIn: nil))]),
    .codex: reading(.codex, own: pool("Codex", win(week, 0.87, resetIn: 106_279))),
    .antigravity: reading(.antigravity, own: nil, parts: [
        pool("Gemini", win(h5, 0.72, resetIn: 9360), win(week, 0.15, resetIn: 340_200)),
        pool("Claude 与 GPT", win(h5, 1, resetIn: nil), win(week, 1, resetIn: nil)),
    ]),
]

var calm = design
calm[.antigravity] = reading(.antigravity, own: nil, parts: [
    pool("Gemini", win(h5, 0.94, resetIn: 8200), win(week, 0.80, resetIn: 340_200)),
    pool("Claude 与 GPT", win(h5, 1, resetIn: nil), win(week, 1, resetIn: nil)),
])

var stale = design
stale[.claude] = reading(.claude, own: pool("Claude", win(h5, 0.90, resetIn: 7020), win(week, 0.89, resetIn: 397_620)),
                         parts: [pool("Fable", win(week, 1, resetIn: nil))], readAt: evening.addingTimeInterval(-3 * 3600))

var empty = design
empty[.claude] = reading(.claude, own: pool("Claude", win(h5, 0, resetIn: 5400), win(week, 0.41, resetIn: 200_000)),
                         parts: [pool("Fable", win(week, 0.66, resetIn: 200_000))])

/// More parts than the card holds: the full ones fold into their provider's line.
var crowded = design
crowded[.claude] = reading(.claude, own: pool("Claude", win(h5, 0.62, resetIn: 9000), win(week, 0.70, resetIn: 300_000)),
                           parts: [pool("Fable", win(week, 1, resetIn: nil)), pool("Opus", win(week, 1, resetIn: nil)),
                                   pool("Sonnet", win(week, 0.55, resetIn: 300_000))])
crowded[.antigravity] = reading(.antigravity, own: nil, parts: [
    pool("Gemini", win(h5, 0.72, resetIn: 9360), win(week, 0.15, resetIn: 340_200)),
    pool("Claude 与 GPT", win(h5, 1, resetIn: nil), win(week, 1, resetIn: nil)),
    pool("Image", win(week, 1, resetIn: nil)),
])

/// Gemini's week used up, as on 2026-12-10.
var usedUp = design
usedUp[.antigravity] = reading(.antigravity, own: nil, parts: [
    pool("Gemini", win(h5, 0.72, resetIn: 9360), win(week, 0, resetIn: 255_600)),
    pool("Claude 与 GPT", win(h5, 1, resetIn: nil), win(week, 1, resetIn: nil)),
])

let all = QuotaProvider.allCases
let cases: [(String, [QuotaProvider: QuotaReading], [QuotaProvider], QuotaProvider?, Double)] = [
    ("设计稿的读数 · 三家", design, all, nil, 0),
    ("两家", design, [.claude, .codex], nil, 0),
    ("一家 · Claude", design, [.claude], nil, 0),
    ("点开 Claude", design, all, .claude, 1),
    ("点开 Antigravity", design, all, .antigravity, 1),
    ("换环中 · 0.5", design, all, .claude, 0.5),
    ("都比时间慢", calm, all, nil, 0),
    ("Claude 3 小时没更新", stale, all, nil, 0),
    ("Claude 5 小时窗口用完", empty, all, nil, 0),
    ("Gemini 每周用完", usedUp, all, nil, 0),
    ("子额度多 · 点开 Claude", crowded, all, .claude, 1),
    ("只登录了 Codex", [.codex: design[.codex]!], all, nil, 0),
    ("还没读到 · 或三家都没登录", [:], all, nil, 0),
]

/// The glyph beside a clock, on a dark and a light bar, at 3x.
func menuBar(_ glyph: QuotaGlyph, dark: Bool) -> NSImage {
    let scale: CGFloat = 3, bar = NSSize(width: 110, height: 24)
    return NSImage(size: NSSize(width: bar.width * scale, height: bar.height * scale), flipped: false) { rect in
        (dark ? NSColor(red: 0.13, green: 0.16, blue: 0.22, alpha: 1) : NSColor(red: 0.86, green: 0.89, blue: 0.93, alpha: 1)).setFill()
        rect.fill()
        NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
        let ink: NSColor = dark ? .white : .black
        let image = glyph.image(), size = QuotaGlyph.size
        let r = NSRect(x: 18, y: (bar.height - size.height) / 2, width: size.width, height: size.height)
        NSImage(size: size, flipped: false) { rr in
            image.draw(in: rr)
            ink.set()
            rr.fill(using: .sourceAtop)
            return true
        }.draw(in: r)
        let text = NSAttributedString(string: "18:33", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink])
        text.draw(at: NSPoint(x: r.maxX + 16, y: (bar.height - text.size().height) / 2))
        return true
    }
}

MainActor.assumeIsolated {
    func label(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.white.opacity(0.35)) }
    func card(_ readings: [QuotaProvider: QuotaReading], _ providers: [QuotaProvider], _ face: QuotaProvider?, _ turn: Double) -> some View {
        QuotaDialContent(board: QuotaBoard(readings: readings, now: evening, providers: providers), now: evening, face: face, turn: turn)
            .clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
    }
    let cells = cases.map { item in
        AnyView(VStack(alignment: .leading, spacing: 8) {
            label(item.0)
            card(item.1, item.2, item.3, item.4)
        }.padding(20))
    }
    func glyph(_ readings: [QuotaProvider: QuotaReading], _ providers: [QuotaProvider] = all) -> QuotaGlyph {
        QuotaGlyph(remaining: QuotaBoard(readings: readings, now: evening, providers: providers).glyph)
    }
    let glyphs: [(String, QuotaGlyph)] = [
        ("三家", glyph(design)),
        ("两家", glyph(design, [.claude, .codex])),
        ("一家", glyph(design, [.antigravity])),
        ("Claude 用完", glyph(empty)),
        ("只登录 Codex", glyph([.codex: design[.codex]!])),
        ("都没登录", glyph([:])),
    ]
    let grid = VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .top, spacing: 24) {
            ForEach(glyphs.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    label("菜单栏 · \(glyphs[i].0)")
                    Image(nsImage: menuBar(glyphs[i].1, dark: true)).resizable().frame(width: 165, height: 36)
                    Image(nsImage: menuBar(glyphs[i].1, dark: false)).resizable().frame(width: 165, height: 36)
                }
            }
        }
        .padding(20)
        ForEach(0..<(cells.count + 3) / 4, id: \.self) { row in
            HStack(alignment: .top, spacing: 0) {
                ForEach(row * 4..<min(cells.count, row * 4 + 4), id: \.self) { cells[$0] }
            }
        }
    }
    .background(Color(red: 0.07, green: 0.075, blue: 0.09))
    let renderer = ImageRenderer(content: grid)
    renderer.scale = 2
    try! NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    print(CommandLine.arguments[1])

    // The design's card alone at 3x, for the README. Written only when a second path is given.
    guard CommandLine.arguments.count > 2 else { return }
    let single = ImageRenderer(content: card(design, all, nil, 0))
    single.scale = 3
    try! NSBitmapImageRep(cgImage: single.cgImage!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    print(CommandLine.arguments[2])
}
