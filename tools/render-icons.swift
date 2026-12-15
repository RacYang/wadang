// The menu bar item in every state the design has, on a dark and a light menu bar, at 4x and 1x.
// Build: see tools/render-icons.sh
import AppKit

func icon(_ status: BatteryStatus? = onBattery, _ quota: QuotaBoard? = board(enough), time: String? = "15:20") -> MenuBarIcon {
    MenuBarIcon(quota: quota.map { .init(segments: $0.segments, now: afternoon) }, time: time, battery: status.map { .init(status: $0) })
}

let rows: [[(String, MenuBarIcon)]] = [
    [("用电池", icon()), ("充电", icon(charging)), ("充满", icon(full)), ("接着电，不充不放", icon(holding)),
     ("接着电还在掉", icon(undersupplied)), ("电量不足", icon(lowBattery))],
    [("都够用", icon()), ("一家用得比时间快", icon(onBattery, board(fast))), ("一家用完", icon(onBattery, board(usedUp))),
     ("一家没登录", icon(onBattery, board(enough.filter { $0.key != .antigravity }))), ("都没读到", icon(onBattery, board([:]))),
     ("只有两家", icon(onBattery, board(enough, [.claude, .codex]))), ("只有一家", icon(onBattery, board(enough, [.claude]))),
     ("读数旧了", icon(onBattery, board(old)))],
    [("时间＋电池", icon(onBattery, nil)), ("额度＋时间", icon(nil)), ("额度＋电池", icon(time: nil)),
     ("只开电池", icon(onBattery, nil, time: nil)), ("只开时间", icon(nil, nil)), ("只开额度", icon(nil, time: nil))],
]

let scale: CGFloat = 4, cell = NSSize(width: 420, height: 170), columns = rows.map(\.count).max()!
let size = NSSize(width: cell.width * CGFloat(columns), height: cell.height * 2 * CGFloat(rows.count))
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext

/// As the menu bar draws it: a template image in the bar's ink, any other in its own colours.
func draw(_ icon: MenuBarIcon, scale: CGFloat, at p: NSPoint, dark: Bool) {
    let image = icon.image(), bounds = CGRect(origin: .zero, size: image.size)
    cg.saveGState()
    cg.translateBy(x: p.x, y: p.y)
    cg.scaleBy(x: scale, y: scale)
    cg.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
    image.draw(in: bounds)
    if image.isTemplate {
        (dark ? NSColor.white : NSColor.black).set()
        bounds.fill(using: .sourceAtop)
    }
    cg.endTransparencyLayer()
    cg.restoreGState()
}

for (band, dark) in (0..<rows.count * 2).map({ ($0, $0 % 2 == 0) }) {
    (dark ? NSColor(red: 0.13, green: 0.14, blue: 0.18, alpha: 1) : NSColor(red: 0.9, green: 0.9, blue: 0.92, alpha: 1)).setFill()
    let y = size.height - CGFloat(band + 1) * cell.height
    NSRect(x: 0, y: y, width: size.width, height: cell.height).fill()
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        for (i, (name, icon)) in rows[band / 2].enumerated() {
            let x = CGFloat(i) * cell.width + 16
            draw(icon, scale: scale, at: NSPoint(x: x, y: y + 64), dark: dark)
            draw(icon, scale: 1, at: NSPoint(x: x, y: y + 34), dark: dark)
            (name as NSString).draw(at: NSPoint(x: x, y: y + 10), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.gray])
        }
    }
}
let out = CommandLine.arguments[1] + "/icons.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
