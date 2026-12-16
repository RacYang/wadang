// The states the design was drawn in, and how a panel is drawn with them, shared by the render tools.
import AppKit

func at(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
/// 14:32 in Los Angeles.
let afternoon = at("2026-12-14T22:32:00Z")
let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

// MARK: battery

/// `watts` into the battery; `minutes` left; `forecast` the change in half an hour.
func battery(_ percent: Int, _ watts: Double, load: Double, adapter: Double? = nil, minutes: Int? = nil, forecast: Double = 0) -> BatteryStatus {
    let reading = BatteryReading(
        percent: percent, batteryWatts: watts, systemLoadWatts: load, adapterInWatts: adapter, externalConnected: adapter != nil,
        fullyCharged: percent == 100 && adapter != nil, fullEnergyWh: 72, currentEnergyWh: 0.72 * Double(percent), systemMinutesToFull: nil, isCharging: adapter != nil && percent < 100)
    var status = BatteryStatus(reading: reading, trend: PowerTrend(battery: watts, load: load, adapter: adapter, isFalling: watts < 0, isMeasured: true), lowPowerMode: false)
    (status.minutesRemaining, status.forecast) = (minutes, forecast)
    return status
}

let onBattery = battery(78, -14, load: 14, minutes: 200, forecast: -0.1)
let charging = battery(78, 31, load: 14, adapter: 45, minutes: 42, forecast: 0.2)
let lowBattery = battery(8, -11, load: 11, minutes: 31, forecast: -0.08)
let undersupplied = battery(47, -34, load: 52, adapter: 18, minutes: 65, forecast: -0.12)
let full = battery(100, 0, load: 12, adapter: 12)

// MARK: quota

func window(_ left: Double, pace: Double?, _ length: TimeInterval = QuotaWindow.week, at now: Date = afternoon) -> QuotaWindow {
    QuotaWindow(length: length, remaining: left, resetsAt: pace.map { now.addingTimeInterval($0 * length) })
}

typealias Readings = [QuotaProvider: QuotaReading]

func reading(_ provider: QuotaProvider, _ windows: [QuotaWindow], parts: [QuotaPool] = [], age: TimeInterval = 0) -> QuotaReading {
    QuotaReading(quota: ProviderQuota(provider: provider, own: QuotaPool(name: provider.name, windows: windows), parts: parts),
                 readAt: afternoon.addingTimeInterval(-age))
}

func readings(codex: Double = 0.48, age: TimeInterval = 0) -> Readings {
    [
        .claude: reading(.claude, [window(0.62, pace: 0.58, QuotaWindow.fiveHours)], age: age),
        .codex: reading(.codex, [window(codex, pace: 0.45)], age: age),
        .antigravity: reading(.antigravity, [window(0.91, pace: 0.8)], age: age),
    ]
}

let enough = readings(), fast = readings(codex: 0.18), usedUp = readings(codex: 0), old = readings(age: 3 * 3600)
let signedOut = fast.filter { $0.key != .antigravity }
/// Claude with several windows: what its figure opens into.
let windows: Readings = fast.merging([
    .claude: reading(.claude, [window(0.62, pace: 0.58, QuotaWindow.fiveHours), window(0.71, pace: 0.64)],
                     parts: [QuotaPool(name: "Opus", windows: [window(0.4, pace: 0.64)])]),
]) { $1 }
/// As many windows as a provider is likely to have.
let manyWindows: Readings = fast.merging([
    .claude: reading(.claude, [window(0.62, pace: 0.58, QuotaWindow.fiveHours), window(0.71, pace: 0.64)],
                     parts: [QuotaPool(name: "Opus", windows: [window(0.4, pace: 0.64)]), QuotaPool(name: "Sonnet", windows: [window(1, pace: nil)]),
                             QuotaPool(name: "Fable", windows: [window(0, pace: 0.64)])]),
]) { $1 }

func board(_ readings: Readings, _ providers: [QuotaProvider] = QuotaProvider.allCases) -> QuotaBoard {
    QuotaBoard(readings: readings, now: afternoon, providers: providers)
}

// MARK: by app

let xcode = AppGroup.app("/Applications/Xcode.app"), chrome = AppGroup.app("/Applications/Google Chrome.app")
let figma = AppGroup.app("/Applications/Figma.app"), slack = AppGroup.app("/Applications/Slack.app")

/// `cores` of this Mac's whole CPU in percent, `watts`, and gigabytes, for each app.
let use: AppUse = {
    func amounts(_ list: [(AppGroup, Double)], _ unit: Double = 1) -> [AppUseMeter.Amount] { list.map { .init(group: $0.0, amount: $0.1 * unit) } }
    return AppUse(cores: amounts([(xcode, 18), (chrome, 6), (slack, 3)], Double(ProcessInfo.processInfo.activeProcessorCount) / 100),
                  watts: amounts([(xcode, 4.6), (chrome, 2.1), (figma, 1.3)]), bytes: amounts([(chrome, 13.8), (xcode, 9.2), (figma, 4.1), (slack, 1.3)], Double(1 << 30)),
                  names: [xcode: "Xcode", chrome: "Chrome", figma: "Figma", slack: "Slack"])
}()

// MARK: load and network

func load(_ cpu: Int, _ memory: Int?, short: Bool = false) -> LoadStatus { LoadStatus(cpu: cpu, memory: memory, memoryIsShort: short) }

/// Megabytes a second.
func online(_ down: Double, _ up: Double, _ kind: NetStatus.Link.Kind = .wifi(bars: 3), tunneled: Bool = false) -> NetStatus {
    .online(.init(kind: kind, isTunneled: tunneled), down: NetSpeed(down * 1e6), up: NetSpeed(up * 1e6))
}

let easy = load(34, 62), short = load(38, 91, short: true), surfing = online(12, 0.8)

// MARK: the panel

let here = ClockFace(afternoon, zone: .fixed(losAngeles))

func content(_ blocks: [Block] = Block.allCases, load: LoadStatus? = easy, use: AppUse? = use, network: NetStatus? = surfing, battery: BatteryStatus? = onBattery,
             quota: QuotaBoard = board(enough), clock: ClockFace? = here) -> PanelContent {
    PanelContent(faces: blocks.map { block in
        switch block {
        case .load: .load(load, use: use)
        case .network: .network(network)
        case .battery: battery.map(BlockFace.battery) ?? BlockFace(block: .battery, tone: .faint, name: "电池", spoken: "")
        case .quota: .quota(quota, now: afternoon)
        }
    }, clock: clock)
}

/// Draws a stage that stands still as the app's own layers show it, the stage's 0, 0 at that of `ctx`, which is y down.
func draw(_ stage: Stage, isDark: Bool, in ctx: CGContext) {
    // `render` takes no notice of a scale that is also one in depth.
    func flatten(_ layer: CALayer) {
        let t = layer.transform
        layer.setAffineTransform(CGAffineTransform(a: t.m11, b: t.m12, c: t.m21, d: t.m22, tx: t.m41, ty: t.m42))
        layer.sublayers?.forEach(flatten)
    }
    let layers = XiaoyuanLayers(), holder = CALayer(), flipped = CALayer(), far: CGFloat = 1000
    layers.place(origin: .zero, at: .zero)
    layers.play(Reel(standing: stage), from: 0, ledge: stage.place.ledge, isDark: isDark, scale: 4)
    flatten(layers.root)
    (holder.frame, flipped.frame) = (CGRect(x: 0, y: 0, width: far, height: far), CGRect(x: 0, y: 0, width: far, height: far))
    // The layer that is rendered takes no notice of its own flip.
    flipped.isGeometryFlipped = true
    flipped.addSublayer(layers.root)
    holder.addSublayer(flipped)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: far)
    ctx.scaleBy(x: 1, y: -1)
    holder.render(in: ctx)
    ctx.restoreGState()
}

/// Draws a panel with the little one in its seat, or beside the list's title, the card's corner at 0, 0.
func draw(_ content: PanelContent, _ list: PanelList? = nil, isDark: Bool, in ctx: CGContext) {
    var content = content
    if let list, let i = content.faces.firstIndex(where: { $0.block == list.block }) { (content.faces[i].leader, content.faces[i].opens) = (nil, nil) }
    PanelScene(layout: content.layout, theme: .of(dark: isDark)).draw(content, list: list, in: ctx)
    guard let seat = content.seat else { return }
    var stage = Stage()
    stage.isStill = true
    (stage.place.seat, stage.place.ledge) = (seat.middle, seat.ledge)
    stage.place.listSeat = CGPoint(x: content.layout.list.minX + 129, y: content.layout.list.minY + 14)
    for place in content.layout.places { stage.place.windows[place.block] = CGPoint(x: place.box.midX, y: place.box.midY) }
    let troubles = content.faces.filter { $0.tone == .alert }.map(\.block)
    stage.read(MacState(cpu: 34, charge: troubles.contains(.battery) ? 8 : 78))
    troubles.forEach { stage.trouble($0, true) }
    stage.comeDown()
    if let list { stage.enter(.block(list.block)) }
    stage.run(2)
    draw(stage, isDark: isDark, in: ctx)
}

func write(_ image: CGImage, _ name: String) {
    let out = CommandLine.arguments[1] + "/\(name).png"
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print(out)
}
