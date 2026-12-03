// Renders the battery glyph for every design state onto dark and light menu bar backgrounds,
// at 1x and 4x, so the drawing can be checked without screen capture.
// Build: see tools/render-icons.sh
import AppKit

func reading(percent: Int, watts: Double, connected: Bool, full: Bool = false) -> BatteryReading {
    BatteryReading(percent: percent, batteryWatts: watts, systemLoadWatts: 30, adapterInWatts: 33,
                   externalConnected: connected, fullyCharged: full,
                   fullEnergyWh: 72, currentEnergyWh: 72 * Double(percent) / 100, systemMinutesToFull: nil)
}

// Every state the icon can show.
let states: [(String, BatteryReading, Bool)] = [
    ("慢速充电 3W", reading(percent: 42, watts: 3, connected: true), false),
    ("正在充电 19W", reading(percent: 42, watts: 19, connected: true), false),
    ("快充 60W", reading(percent: 42, watts: 60, connected: true), false),
    ("快充将满 90%", reading(percent: 90, watts: 60, connected: true), false),
    ("供电不足 16%", reading(percent: 16, watts: -39, connected: true), false),
    ("供电不足 85%", reading(percent: 85, watts: -10, connected: true), false),
    ("暂停充电 80%", reading(percent: 80, watts: 0.2, connected: true), false),
    ("充电完成", reading(percent: 100, watts: 0, connected: true, full: true), false),
    ("电池 轻 −6W", reading(percent: 62, watts: -6, connected: false), false),
    ("电池 重 −30W", reading(percent: 62, watts: -30, connected: false), false),
    ("电量不足 8%", reading(percent: 8, watts: -9, connected: false), false),
    ("省电 用电池", reading(percent: 35, watts: -8, connected: false), true),
    ("省电 充电中", reading(percent: 42, watts: 19, connected: true), true),
]

let scale: CGFloat = 4
let cellW: CGFloat = 150, cellH: CGFloat = 120, columns = 7
let rows = (states.count + columns - 1) / columns
let canvas = NSSize(width: cellW * CGFloat(columns), height: cellH * 2 * CGFloat(rows))
let out = NSImage(size: canvas)
out.lockFocus()
// Paint every band first so a short last row has no bare cells.
for band in 0..<(rows * 2) {
    (band % 2 == 0 ? NSColor(red: 0.06, green: 0.43, blue: 0.34, alpha: 1) : NSColor(red: 0.83, green: 0.90, blue: 0.91, alpha: 1)).setFill()
    NSRect(x: 0, y: canvas.height - CGFloat(band + 1) * cellH, width: canvas.width, height: cellH).fill()
}
for (row, dark) in [true, false].enumerated() {
    let bg = dark ? NSColor(red: 0.06, green: 0.43, blue: 0.34, alpha: 1) : NSColor(red: 0.83, green: 0.90, blue: 0.91, alpha: 1)
    let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
    for (i, s) in states.enumerated() {
        let origin = NSPoint(x: CGFloat(i % columns) * cellW, y: canvas.height - CGFloat((i / columns) * 2 + row + 1) * cellH)
        bg.setFill()
        NSRect(origin: origin, size: NSSize(width: cellW, height: cellH)).fill()
        let status = BatteryStatus(reading: s.1, averagedBatteryWatts: s.1.batteryWatts,
                                   averagedLoad: 30, averagedAdapter: 33, lowPowerMode: s.2)
        let icon = BatteryIcon(status: status).image()
        appearance.performAsCurrentDrawingAppearance {
            let tint: NSColor = dark ? .white : .black
            func draw(_ size: NSSize, at p: NSPoint) {
                let img = NSImage(size: size, flipped: false) { rect in
                    icon.draw(in: rect)
                    if icon.isTemplate {
                        tint.set()
                        rect.fill(using: .sourceAtop)
                    }
                    return true
                }
                img.draw(in: NSRect(origin: p, size: size))
            }
            let big = NSSize(width: BatteryIcon.size.width * scale, height: BatteryIcon.size.height * scale)
            draw(big, at: NSPoint(x: origin.x + (cellW - big.width) / 2, y: origin.y + 50))
            draw(BatteryIcon.size, at: NSPoint(x: origin.x + (cellW - BatteryIcon.size.width) / 2, y: origin.y + 28))
        }
        if row == 0 {
            (s.0 as NSString).draw(at: NSPoint(x: origin.x + 8, y: origin.y + 6),
                                   withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white])
        }
    }
}
out.unlockFocus()

let rep = NSBitmapImageRep(data: out.tiffRepresentation!)!
let path = CommandLine.arguments[1]
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
print(path)
