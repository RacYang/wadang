// Renders the clock card in its states plus the menu bar text to build/render/clock.png.
// Build: see tools/render-clock.sh
import AppKit
import SwiftUI

func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
let la = zone("America/Los_Angeles")
/// 2026-12-02 22:05:30 UTC = 14:05 in Los Angeles.
let afternoon = Date(timeIntervalSince1970: 1_796_249_130)
/// 2026-12-03 07:40 UTC = 23:40 in Los Angeles.
let lateNight = Date(timeIntervalSince1970: 1_796_283_600)
let catalog = ClockZoneCatalog(at: afternoon)

func field(_ text: String) -> some View {
    Text(text.isEmpty ? "搜索城市" : text)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(text.isEmpty ? 0.3 : 0.85))
        .frame(maxWidth: .infinity, alignment: .leading)
}

let cases: [(String, AnyView)] = [
    ("上海 16:33 · 本地 00:33", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_796_373_180), zone: .fixed(zone("Asia/Shanghai")), system: la))),
    ("跟随系统 · 06:50 黎明", AnyView(ClockDialContent(now: afternoon.addingTimeInterval(-26100), zone: .system, system: la))),
    ("跟随系统 · 14:05", AnyView(ClockDialContent(now: afternoon, zone: .system, system: la))),
    ("上海 17:26 · 月亮", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_796_289_960), zone: .fixed(zone("Asia/Shanghai")), system: la))),
    ("洛杉矶 12-23 22:00 · 近满月", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_798_092_000), zone: .system, system: la))),
    ("开卡重演 · 走到 40%", AnyView(ClockDialContent(now: afternoon, zone: .system, system: la, reveal: 0.4, settle: 0))),
    ("开卡重演 · 东京走到 75%", AnyView(ClockDialContent(now: afternoon, zone: .fixed(zone("Asia/Tokyo")), system: la, reveal: 0.75, settle: 0))),
    ("跟随系统 · 17:05 黄昏", AnyView(ClockDialContent(now: afternoon.addingTimeInterval(10800), zone: .system, system: la))),
    ("跟随系统 · 23:40 深夜", AnyView(ClockDialContent(now: lateNight, zone: .system, system: la))),
    ("东京（空心圈＝本地）", AnyView(ClockDialContent(now: afternoon, zone: .fixed(zone("Asia/Tokyo")), system: la))),
    ("伦敦", AnyView(ClockDialContent(now: afternoon, zone: .fixed(zone("Europe/London")), system: la))),
    ("凤凰城（本地与太阳同高）", AnyView(ClockDialContent(now: afternoon, zone: .fixed(zone("America/Phoenix")), system: la))),
    ("丹佛（本地贴近太阳）", AnyView(ClockDialContent(now: afternoon, zone: .fixed(zone("America/Denver")), system: la))),
    ("上海 00:35（一天刚开始）", AnyView(ClockDialContent(now: afternoon.addingTimeInterval(-19800), zone: .fixed(zone("Asia/Shanghai")), system: la))),
    ("上海 21:42（冬天低日）", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_796_305_320), zone: .fixed(zone("Asia/Shanghai")), system: la))),
    ("新加坡 15:00（赤道）", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_796_281_200), zone: .fixed(zone("Asia/Singapore")), system: la))),
    ("奥斯陆 12:00（极低日）", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_796_295_600), zone: .fixed(zone("Europe/Oslo")), system: la))),
    ("东京 6-21 12:00（夏至）", AnyView(ClockDialContent(now: Date(timeIntervalSince1970: 1_782_010_800), zone: .fixed(zone("Asia/Tokyo")), system: la))),
    ("选时区", AnyView(ClockPickerContent(now: afternoon, zone: .system, system: la,
                                         results: Array(catalog.search("").drop { $0.zone.secondsFromGMT(for: afternoon) < -8 * 3600 }.prefix(8)),
                                         showsFollowSystem: true, field: field(""), scrolls: false))),
    ("搜「dong」", AnyView(ClockPickerContent(now: afternoon, zone: .fixed(zone("Asia/Tokyo")), system: la,
                                            results: catalog.search("dong"), showsFollowSystem: false,
                                            field: field("dong"), scrolls: false))),
]

/// The menu bar text beside the battery glyph, at 3x, on a dark and a light bar.
func menuBar(weight: NSFont.Weight, dark: Bool) -> NSImage {
    let scale: CGFloat = 3, bar = NSSize(width: 120, height: 24)
    let text = NSAttributedString(string: "14:05", attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: weight),
        .foregroundColor: dark ? NSColor.white : NSColor.black,
    ])
    return NSImage(size: NSSize(width: bar.width * scale, height: bar.height * scale), flipped: false) { rect in
        (dark ? NSColor(red: 0.13, green: 0.16, blue: 0.22, alpha: 1) : NSColor(red: 0.86, green: 0.89, blue: 0.93, alpha: 1)).setFill()
        rect.fill()
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: scale, y: scale)
        let size = text.size()
        text.draw(at: NSPoint(x: 18, y: (bar.height - size.height) / 2))
        // Battery glyph stand-in from the app, 20pt to the right.
        let reading = BatteryReading(percent: 62, batteryWatts: -6, systemLoadWatts: 6, adapterInWatts: 0,
                                     externalConnected: false, fullyCharged: false, fullEnergyWh: 72,
                                     currentEnergyWh: 44, systemMinutesToFull: nil)
        let status = BatteryStatus(reading: reading, averagedBatteryWatts: -6, averagedLoad: 6, averagedAdapter: 0, lowPowerMode: false)
        let icon = BatteryIcon(status: status).image()
        let r = NSRect(x: 18 + size.width + 20, y: (bar.height - BatteryIcon.size.height) / 2,
                       width: BatteryIcon.size.width, height: BatteryIcon.size.height)
        let tinted = NSImage(size: r.size, flipped: false) { rr in
            icon.draw(in: rr)
            (dark ? NSColor.white : NSColor.black).set()
            rr.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: r)
        return true
    }
}

MainActor.assumeIsolated {
    func label(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.white.opacity(0.35)) }
    let cells = cases.map { item in
        AnyView(VStack(alignment: .leading, spacing: 8) {
            label(item.0)
            item.1.clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
        }.padding(20))
    }
    let grid = VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .top, spacing: 24) {
            ForEach([("菜单栏 · 中粗", NSFont.Weight.medium), ("菜单栏 · 粗", NSFont.Weight.semibold)], id: \.0) { name, weight in
                VStack(alignment: .leading, spacing: 8) {
                    label(name)
                    Image(nsImage: menuBar(weight: weight, dark: true)).resizable().frame(width: 240, height: 48)
                    Image(nsImage: menuBar(weight: weight, dark: false)).resizable().frame(width: 240, height: 48)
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
    let cg = renderer.cgImage!
    let out = URL(fileURLWithPath: CommandLine.arguments[1])
    try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: out)
    print(out.path)

    // The opening replay frame by frame (close to the live card's ease in and out), one place per row, to check
    // that everything moves smoothly. Written only when a second path is given.
    guard CommandLine.arguments.count > 2 else { return }
    /// 2026-12-03 09:16 UTC: 17:16 in Shanghai, 01:16 in Los Angeles.
    let shanghaiEvening = Date(timeIntervalSince1970: 1_796_289_360)
    let rows: [(String, Date, ClockZone)] = [
        ("上海 17:16 · 本地 01:16", shanghaiEvening, .fixed(zone("Asia/Shanghai"))),
        ("东京 07:05 · 本地 14:05", afternoon, .fixed(zone("Asia/Tokyo"))),
        ("凤凰城 15:05 · 本地 14:05", afternoon, .fixed(zone("America/Phoenix"))),
    ]
    // Eight frames of the replay, then two of the moon and here fading in.
    let steps: [(reveal: Double, settle: Double)] = (0...7).map { (Double($0) / 7, 0) } + [(1, 0.5), (1, 1)]
    let strip = VStack(alignment: .leading, spacing: 12) {
        ForEach(rows.indices, id: \.self) { r in
            VStack(alignment: .leading, spacing: 6) {
                label(rows[r].0)
                HStack(spacing: 8) {
                    ForEach(steps.indices, id: \.self) { i in
                        let t = steps[i].reveal, eased = (1 - cos(.pi * t)) / 2
                        ClockDialContent(now: rows[r].1, zone: rows[r].2, system: la, reveal: eased, settle: steps[i].settle)
                            .clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
                    }
                }
            }
        }
    }
    .padding(20)
    .background(Color(red: 0.07, green: 0.075, blue: 0.09))
    let stripRenderer = ImageRenderer(content: strip)
    stripRenderer.scale = 1
    try! NSBitmapImageRep(cgImage: stripRenderer.cgImage!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    print(CommandLine.arguments[2])
}
