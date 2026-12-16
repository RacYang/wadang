// The panel in every state the design has, light and dark.
// Build: see tools/render-panel.sh
import AppKit
import SwiftUI

typealias Cell = (name: String, content: PanelContent, list: PanelList?)

func cell(_ name: String, _ content: PanelContent, _ list: PanelList? = nil) -> Cell { (name, content, list) }
let pace = board(fast), several = board(manyWindows)

let sheets: [(String, [Cell])] = [
    ("panel", [
        cell("平时", content()), cell("全部有事", content(load: load(96, 62), network: .offline, battery: lowBattery, quota: pace)),
        cell("内存吃紧", content(load: short)), cell("CPU 占满，充满", content(load: load(100, 78), network: online(900, 400), battery: full)),
        cell("很闲", content(load: load(2, 20), network: online(0, 0, .wifi(bars: 1)), battery: charging, quota: board(usedUp))), cell("都没读到", content(load: nil, network: nil, battery: nil, quota: board([:]))),
        cell("有线，读数旧了", content(network: online(0.34, 0.012, .wired), quota: board(old))), cell("经代理或 VPN，接着电还在掉", content(network: online(86, 24, tunneled: true), battery: undersupplied)),
    ]),
    ("panel-open", [
        cell("谁在占 CPU", content(), .load(.cpu, easy, use: use)), cell("谁占着内存", content(load: short), .load(.memory, short, use: use)),
        cell("电池", content(), .battery(onBattery, use: use)), cell("充电", content(battery: charging), .battery(charging, use: use)),
        cell("供电不足", content(battery: undersupplied), .battery(undersupplied, use: use)), cell("额度", content(quota: pace), .quota(pace, now: afternoon)),
        cell("某家的各个窗口", content(quota: several), .provider(.claude, several, now: afternoon)), cell("一家没登录", content(quota: board(signedOut)), .quota(board(signedOut), now: afternoon)),
    ]),
    ("panel-fewer", [
        cell("三样", content([.load, .network, .quota])), cell("两样", content([.battery, .quota])), cell("一样", content([.quota])), cell("只有时间", content([])),
        cell("没有时间", content(clock: nil)), cell("长城市名，它留在菜单栏", content(clock: ClockFace(afternoon, zone: .fixed(TimeZone(identifier: "America/Argentina/Buenos_Aires")!)))),
    ]),
]

let size = CGSize(width: 460, height: 340)
for (name, cells) in sheets {
    let columns = 2, rows = (cells.count + columns - 1) / columns, width = size.width * CGFloat(columns * 2)
    write(PaperPainter.image(CGRect(x: 0, y: 0, width: width, height: size.height * CGFloat(rows)), scale: 1.5) { ctx in
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for (i, isDark) in [false, true].enumerated() {
            for (k, cell) in cells.enumerated() {
                let corner = CGPoint(x: size.width * CGFloat(i * columns + k % columns), y: size.height * CGFloat(k / columns))
                ctx.setFillColor(PaperColor(isDark ? 0x4B5665 : 0xB7C4C9).cg)
                ctx.fill(CGRect(origin: corner, size: size))
                (cell.name as NSString).draw(at: NSPoint(x: corner.x + 18, y: corner.y + 8), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: isDark ? NSColor.white : .black])
                ctx.saveGState()
                ctx.translateBy(x: corner.x + 18, y: corner.y + 30)
                draw(cell.content, cell.list, isDark: isDark, in: ctx)
                ctx.restoreGState()
            }
        }
    }!, name)
}

// The README's pictures (docs/images): the panel, and a list open in it, with room for the shadow.
func picture(_ name: String, _ content: PanelContent, _ list: PanelList? = nil, isDark: Bool) {
    write(PaperPainter.image(CGRect(origin: CGPoint(x: -22, y: -12), size: CGSize(width: 468, height: 330)), scale: 2) { draw(content, list, isDark: isDark, in: $0) }!, name)
}
picture("readme-panel", content(), isDark: false)
picture("readme-panel-dark", content(load: short, quota: pace), isDark: true)
picture("readme-load", content(), .load(.cpu, easy, use: use), isDark: false)
picture("readme-battery", content(battery: charging), .battery(charging, use: use), isDark: true)
