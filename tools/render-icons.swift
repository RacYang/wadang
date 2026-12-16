// The menu bar item in every state the design has, on a light and a dark menu bar, at 4x and 1x.
// Build: see tools/render-icons.sh
import AppKit

struct Item {
    let picture: MenuBarPicture
    var stage: Stage?
}

func item(_ mac: MacState = MacState(cpu: 5, charge: 78), _ troubles: [Block] = [], time: String? = "14:32", isKnown: Bool = true, isAsked: Bool = false) -> Item {
    var stage = Stage()
    (stage.place.middle, stage.place.hasClock) = (MenuBarPicture.height / 2, time != nil)
    stage.read(mac)
    if !isKnown { stage.know(false) }
    troubles.forEach { stage.trouble($0, true) }
    // Long enough for all of it, then without its breath.
    stage.run(8)
    if isAsked {
        stage.hover(true)
        stage.run(0.6)
    }
    stage.isStill = true
    stage.run(0.2)
    return Item(picture: MenuBarPicture(time: time, hasXiaoyuan: true, isSaying: !stage.frame.marks.isEmpty), stage: stage)
}

func mac(_ cpu: Double = 5, download: Double = 0, charge: Double = 78, isPlugged: Bool = false, isShort: Bool = false, isUsedUp: Bool = false) -> MacState {
    MacState(cpu: cpu, download: download, charge: charge, isPlugged: isPlugged, isShortOfPower: isShort, quotaIsUsedUp: isUsedUp)
}

let rows: [[(String, Item)]] = [
    [("没事", item()), ("在忙", item(mac(70))), ("在下载", item(mac(download: 30))), ("电快到 10%", item(mac(charge: 11))), ("都没读到", item(isKnown: false))],
    [("断网", item(mac(), [.network])), ("CPU 或内存", item(mac(97), [.load])), ("电量低", item(mac(charge: 7), [.battery])), ("接着电还在掉", item(mac(isPlugged: true, isShort: true), [.battery])), ("额度用得快", item(mac(), [.quota]))],
    [("额度用完", item(mac(isUsedUp: true), [.quota])), ("又忙又没电", item(mac(97, charge: 7), [.load, .battery])), ("断网又没电", item(mac(charge: 7), [.network, .battery])), ("移上去，没事", item(isAsked: true)), ("移上去，接着电", item(mac(isPlugged: true), isAsked: true))],
    [("移上去，在忙", item(mac(70), isAsked: true)), ("移上去，在下载", item(mac(download: 30), isAsked: true)), ("没有时间", item(time: nil)), ("没有时间，断网", item(mac(), [.network], time: nil)), ("只有时间", Item(picture: MenuBarPicture(time: "14:32", hasXiaoyuan: false)))],
]

/// As the menu bar draws it: a template image in the bar's ink, any other in its own colours.
func draw(_ item: Item, scale: CGFloat, at p: CGPoint, isDark: Bool, in ctx: CGContext) {
    let image = item.picture.image(), bounds = CGRect(origin: .zero, size: image.size)
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y)
    ctx.scaleBy(x: scale, y: scale)
    ctx.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
    image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    if image.isTemplate {
        (isDark ? NSColor.white : .black).set()
        bounds.fill(using: .sourceAtop)
    }
    ctx.endTransparencyLayer()
    if let stage = item.stage {
        ctx.translateBy(x: item.picture.width, y: 0)
        draw(stage, isDark: isDark, in: ctx)
    }
    ctx.restoreGState()
}

func bar(_ isDark: Bool, _ body: () -> Void) { NSAppearance(named: isDark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance(body) }
let papers = [PaperColor(0xE6E8EB), PaperColor(0x21252E)]

let cell = CGSize(width: 480, height: 170), columns = rows.map(\.count).max()!
write(PaperPainter.image(CGRect(x: 0, y: 0, width: cell.width * CGFloat(columns), height: cell.height * 2 * CGFloat(rows.count)), scale: 1) { ctx in
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    for (r, row) in rows.enumerated() {
        for (d, isDark) in [false, true].enumerated() {
            let y = CGFloat(r * 2 + d) * cell.height
            ctx.setFillColor(papers[d].cg)
            ctx.fill(CGRect(x: 0, y: y, width: cell.width * CGFloat(columns), height: cell.height))
            for (i, (name, item)) in row.enumerated() {
                let x = CGFloat(i) * cell.width + 16
                bar(isDark) {
                    draw(item, scale: 4, at: CGPoint(x: x, y: y + 12), isDark: isDark, in: ctx)
                    draw(item, scale: 1, at: CGPoint(x: x, y: y + 112), isDark: isDark, in: ctx)
                }
                (name as NSString).draw(at: NSPoint(x: x, y: y + 142), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.gray])
            }
        }
    }
}!, "icons")

// The README's picture (docs/images): nothing to look at, no connection, and too much load.
write(PaperPainter.image(CGRect(x: 0, y: 0, width: 468, height: 76), scale: 2) { ctx in
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    for (d, isDark) in [false, true].enumerated() {
        ctx.setFillColor(papers[d].cg)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: CGFloat(d) * 40, width: 468, height: 36), cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        for (right, item) in [(CGFloat(118), item()), (275, item(mac(), [.network])), (432, item(mac(97), [.load]))] {
            bar(isDark) { draw(item, scale: 1, at: CGPoint(x: right - item.picture.width, y: CGFloat(d) * 40 + 7), isDark: isDark, in: ctx) }
        }
    }
}!, "readme-menu-bar")
