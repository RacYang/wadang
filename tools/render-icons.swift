// The menu bar item in every state the design has, on a dark and a light menu bar, at 4x and 1x.
// Build: see tools/render-icons.sh
import AppKit

func icon(_ modules: [Module] = Module.allCases, _ status: BatteryStatus = onBattery, _ quota: QuotaBoard = board(enough),
          _ load: LoadStatus? = easy, _ network: NetStatus? = surfing) -> MenuBarIcon {
    MenuBarIcon(parts: modules.map { module in
        switch module {
        case .quota: .tile(.quota(quota.segments, now: afternoon))
        case .network: .tile(.network(network))
        case .clock: .time("14:32")
        case .load: .tile(.load(load))
        case .battery: .tile(.battery(status))
        }
    })
}
let all = Module.allCases

let rows: [[(String, MenuBarIcon)]] = [
    [("用电池", icon()), ("充电", icon(all, charging)), ("充满", icon(all, full)), ("接着电还在掉", icon(all, undersupplied)), ("电量不足", icon(all, lowBattery))],
    [("额度用得比时间快", icon(all, full, board(fast))), ("额度用完", icon(all, full, board(usedUp))), ("额度都没读到", icon(all, full, board([:]))),
     ("额度读数旧了", icon(all, full, board(old))), ("都没读到", icon(all, full, board([:]), nil, nil))],
    [("有线", icon(all, full, board(enough), easy, online(0.34, 0.01, .wired))), ("断网", icon(all, full, board(enough), easy, .offline)),
     ("CPU 很高", icon(all, full, board(enough), load(96, 62))), ("内存吃紧", icon(all, full, board(enough), load(38, 91, short: true))),
     ("很闲", icon(all, full, board(enough), load(2, 20), online(0, 0)))],
    [("没有电池", icon([.quota, .network, .clock, .load])), ("三项", icon([.network, .clock, .battery])), ("没有时间", icon([.load, .battery])),
     ("一项", icon([.battery])), ("只有时间", icon([.clock]))],
]

let scale: CGFloat = 4, cell = NSSize(width: 480, height: 170), columns = rows.map(\.count).max()!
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
