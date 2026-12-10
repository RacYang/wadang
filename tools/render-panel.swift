// Renders the dial panel in every state to build/render/panel.png, four per row, and the pulse
// at four moments to build/render/pulse.png.
import AppKit
import SwiftUI
func props(power: Int64, connected: Bool, percent: Int, load: Int, adapterIn: Int,
           full: Bool = false, toFull: Int = 65535) -> [String: Any] {
    let p: [String: Any] = [
        "CurrentCapacity": NSNumber(value: percent),
        "ExternalConnected": NSNumber(value: connected),
        "FullyCharged": NSNumber(value: full),
        "Voltage": NSNumber(value: 11800),
        "AvgTimeToFull": NSNumber(value: toFull),
        "PowerTelemetryData": ["SystemLoad": NSNumber(value: load), "SystemPowerIn": NSNumber(value: adapterIn)],
        "BatteryData": [
            "BatteryPower": NSNumber(value: UInt64(bitPattern: power)),
            "AppleRawCurrentCapacity": NSNumber(value: 6246 * percent / 100),
            "AppleRawMaxCapacity": NSNumber(value: 6246),
        ],
    ]
    return p
}

let cases: [(String, [String: Any], Bool)] = [
    ("正在充电", props(power: 16_000, connected: true, percent: 21, load: 17_000, adapterIn: 33_000, toFull: 312), false),
    ("慢速充电", props(power: 3_000, connected: true, percent: 21, load: 27_000, adapterIn: 30_000, toFull: 700), false),
    ("充电完成", props(power: 0, connected: true, percent: 100, load: 9_000, adapterIn: 9_000, full: true), false),
    ("暂停充电", props(power: 0, connected: true, percent: 80, load: 11_000, adapterIn: 11_000), false),
    ("供电不足", props(power: -38_576, connected: true, percent: 16, load: 71_803, adapterIn: 33_227), false),
    ("用电池", props(power: -9_000, connected: false, percent: 63, load: 9_000, adapterIn: 0), false),
    ("电量不足", props(power: -6_000, connected: false, percent: 8, load: 6_000, adapterIn: 0), false),
    ("省电模式", props(power: -5_000, connected: false, percent: 18, load: 5_000, adapterIn: 0), true),
]

let size = Card.size
var cells: [AnyView] = []
for item in cases {
    let reading = BatteryReading.parse(item.1)!
    let status = BatteryStatus(reading: reading, averagedBatteryWatts: reading.batteryWatts,
                               averagedLoad: reading.systemLoadWatts, averagedAdapter: reading.adapterInWatts,
                               lowPowerMode: item.2)
    cells.append(AnyView(VStack(alignment: .leading, spacing: 8) {
        Text(item.0).font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
        BatteryPanelContent(status: status)
            .clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
    }
    .padding(20)))
}
MainActor.assumeIsolated {
    let grid = VStack(spacing: 0) {
        ForEach(0..<2, id: \.self) { row in
            HStack(spacing: 0) { ForEach(0..<4, id: \.self) { cells[row * 4 + $0] } }
        }
    }
    .background(Color(red: 0.07, green: 0.075, blue: 0.09))
    let renderer = ImageRenderer(content: grid)
    renderer.scale = 2
    let cg = renderer.cgImage!
    let out = URL(fileURLWithPath: CommandLine.arguments[1])
    try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: out)
    print(out.path)

    // The pulse across one run, plugged in and full (14W in, 13W used), then charging.
    func status(_ p: [String: Any]) -> BatteryStatus {
        let r = BatteryReading.parse(p)!
        return BatteryStatus(reading: r, averagedBatteryWatts: r.batteryWatts, averagedLoad: r.systemLoadWatts,
                             averagedAdapter: r.adapterInWatts, lowPowerMode: false)
    }
    let full = status(props(power: 0, connected: true, percent: 100, load: 13_000, adapterIn: 14_000, full: true))
    let charging = status(props(power: 16_000, connected: true, percent: 21, load: 17_000, adapterIn: 33_000, toFull: 312))
    let onBattery = status(props(power: -9_000, connected: false, percent: 63, load: 9_000, adapterIn: 0))
    let moments = [0.35, 0.6, 0.8, 1.0, 1.25, 1.5]
    let film = VStack(spacing: 0) {
        ForEach(Array([full, charging, onBattery].enumerated()), id: \.offset) { _, s in
            HStack(spacing: 0) {
                ForEach(moments, id: \.self) { t in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(format: "%.2fs", t)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
                        BatteryPanelContent(status: s, moment: t)
                            .clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
                    }
                    .padding(20)
                }
            }
        }
    }
    .background(Color(red: 0.07, green: 0.075, blue: 0.09))
    let filmRenderer = ImageRenderer(content: film)
    filmRenderer.scale = 1
    let filmOut = URL(fileURLWithPath: CommandLine.arguments[2])
    try! NSBitmapImageRep(cgImage: filmRenderer.cgImage!).representation(using: .png, properties: [:])!.write(to: filmOut)
    print(filmOut.path)

    // The ring turned to where the power goes, with apps' CPU power as measured on a real Mac: the
    // turn on a quiet Mac on battery, then charging, a compile, before any app is measured, and
    // with the apps above the Mac's total.
    let terminal = AppGroup.app("/System/Applications/Utilities/Terminal.app")
    let music = AppGroup.app("/System/Applications/Music.app")
    let photos = AppGroup.app("/System/Applications/Photos.app")
    let quiet: [(group: AppGroup, watts: Double)] = [(terminal, 0.34), (music, 0.07), (.system, 0.06), (photos, 0.05)]
    let busy = status(props(power: -11_000, connected: false, percent: 63, load: 11_000, adapterIn: 0))
    let heavy = status(props(power: -9_000, connected: true, percent: 41, load: 42_000, adapterIn: 33_000))
    let light = status(props(power: -5_000, connected: false, percent: 63, load: 5_000, adapterIn: 0))
    func ring(_ s: BatteryStatus, _ apps: [(group: AppGroup, watts: Double)]) -> UseRing {
        UseRing(load: s.loadWatts!, apps: apps, ticks: BatteryDial.marks)
    }
    let uses: [(String, BatteryStatus, UseRing, Double)] = [
        ("0.25", busy, ring(busy, quiet), 0.25),
        ("0.5", busy, ring(busy, quiet), 0.5),
        ("0.75", busy, ring(busy, quiet), 0.75),
        ("用电池", busy, ring(busy, quiet), 1),
        ("充电", charging, ring(charging, quiet), 1),
        ("编译", heavy, ring(heavy, [(terminal, 27.4), (.system, 1.7), (music, 0.18), (photos, 0.14)]), 1),
        ("还没测到", onBattery, ring(onBattery, []), 1),
        ("超过总数", light, ring(light, [(terminal, 4), (music, 2)]), 1),
    ]
    let useGrid = VStack(spacing: 0) {
        ForEach(0..<2, id: \.self) { row in
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { column in
                    let item = uses[row * 4 + column]
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.0).font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
                        BatteryPanelContent(status: item.1, use: item.2, useShown: item.3)
                            .clipShape(RoundedRectangle(cornerRadius: Card.cornerRadius, style: .continuous))
                    }
                    .padding(20)
                }
            }
        }
    }
    .background(Color(red: 0.07, green: 0.075, blue: 0.09))
    let useRenderer = ImageRenderer(content: useGrid)
    useRenderer.scale = 2
    // App icons make the renderer go to extended range; the sheet is plain sRGB.
    let useRep = NSBitmapImageRep(cgImage: useRenderer.cgImage!).converting(to: .sRGB, renderingIntent: .default)!
    let useOut = URL(fileURLWithPath: CommandLine.arguments[3])
    try! useRep.representation(using: .png, properties: [:])!.write(to: useOut)
    print(useOut.path)
}
