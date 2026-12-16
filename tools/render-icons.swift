// The menu bar item in every state the design has, on a light and a dark menu bar, at 4x and 1x.
// Build: see tools/render-icons.sh
import AppKit

func item(_ troubles: [Block] = [], time: String? = "14:32", isPlugged: Bool = false, isShortOfPower: Bool = false, isNight: Bool = false, isKnown: Bool = true) -> MenuBarPicture {
    var stage = Stage()
    stage.isStill = true
    stage.place.time = MenuBarPicture.span(of: time)
    stage.turn(night: isNight)
    stage.know(isKnown)
    stage.shortOfPower(isShortOfPower)
    stage.plug(isPlugged)
    troubles.forEach { stage.trouble($0, true) }
    stage = stage.ahead().end
    return MenuBarPicture(time: time, room: stage.room, frame: stage.frame, corner: CGPoint(x: stage.place.right, y: stage.place.middle), isShortOfPower: isShortOfPower)
}

let rows: [[(String, MenuBarPicture)]] = [
    [("没事", item()), ("接着电", item(isPlugged: true)), ("深夜", item(isNight: true)), ("都没读到", item(isKnown: false))],
    [("断网", item([.network])), ("CPU 或内存", item([.load])), ("电量低", item([.battery])), ("接着电还在掉", item([.battery], isPlugged: true, isShortOfPower: true)), ("额度", item([.quota]))],
    [("两件", item([.network, .quota])), ("三件", item([.network, .battery, .quota])), ("四件", item(Block.allCases)), ("深夜出事", item([.load], isNight: true))],
    [("没有时间", item(time: nil)), ("没有时间，两件", item([.network, .quota], time: nil)), ("只有时间", MenuBarPicture(time: "14:32"))],
]

/// As the menu bar draws it: a template image in the bar's ink, any other in its own colours.
func draw(_ picture: MenuBarPicture, scale: CGFloat, at p: CGPoint, isDark: Bool, in ctx: CGContext) {
    let image = picture.image(), bounds = CGRect(origin: .zero, size: image.size)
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
            for (i, (name, picture)) in row.enumerated() {
                let x = CGFloat(i) * cell.width + 16
                bar(isDark) {
                    draw(picture, scale: 4, at: CGPoint(x: x, y: y + 12), isDark: isDark, in: ctx)
                    draw(picture, scale: 1, at: CGPoint(x: x, y: y + 112), isDark: isDark, in: ctx)
                }
                (name as NSString).draw(at: NSPoint(x: x, y: y + 142), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.gray])
            }
        }
    }
}!, "icons")

// The README's picture (docs/images): nothing to look at, one thing, and all four.
write(PaperPainter.image(CGRect(x: 0, y: 0, width: 468, height: 76), scale: 2) { ctx in
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    for (d, isDark) in [false, true].enumerated() {
        ctx.setFillColor(papers[d].cg)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: CGFloat(d) * 40, width: 468, height: 36), cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        for (right, picture) in [(CGFloat(118), item()), (268, item([.network])), (434, item(Block.allCases))] {
            bar(isDark) { draw(picture, scale: 1, at: CGPoint(x: right - picture.width, y: CGFloat(d) * 40 + 7), isDark: isDark, in: ctx) }
        }
    }
}!, "readme-menu-bar")
