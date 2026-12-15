// The panel in every state the design has, light and dark, at 2x.
// Build: see tools/render-panel.sh
import AppKit
import SwiftUI

let five = Module.allCases
let here = ClockGauge(now: afternoon, zone: .system, system: losAngeles)

func panel(_ modules: [Module] = five, focus: Module? = nil, drill: PanelState.Drill? = nil, _ status: BatteryStatus = charging,
           use: AppUse? = nil, clock: ClockGauge = here, quota: QuotaBoard = board(fast), load: LoadStatus? = easy, cpuUse: AppUse? = nil,
           network: NetStatus? = surfing, moment: Double? = nil) -> AnyView {
    AnyView(PanelContent(arrangement: Arrangement(modules: modules, focus: focus), drill: drill, battery: BatteryGauge(status: status), use: use,
                         load: LoadGauge(status: load), cpuUse: cpuUse, network: NetGauge(status: network),
                         clock: clock, board: quota, now: afternoon, moment: moment).modifier(CardShape()))
}

func picker(_ zone: ClockZone, _ query: String, width: CGFloat) -> AnyView {
    let catalog = ClockZoneCatalog(at: afternoon), all = catalog.search(query)
    // Unscrolled, the list starts at its west end; show it from Honolulu on.
    let from = query.isEmpty ? all.firstIndex { $0.zone.identifier == "Pacific/Honolulu" } ?? 0 : 0
    return AnyView(ZonePickerContent(
        now: afternoon, zone: zone, system: losAngeles, width: width, results: Array(all[from...].prefix(8)), showsFollowSystem: query.isEmpty,
        field: Text(query.isEmpty ? "搜索城市" : query).font(.system(size: 10.5)).opacity(query.isEmpty ? 0.6 : 1)
            .frame(maxWidth: .infinity, alignment: .leading),
        scrolls: false).modifier(CardShape()))
}

func clock(_ now: Date, _ zone: ClockZone = .system) -> ClockGauge { ClockGauge(now: now, zone: zone, system: losAngeles) }
func fixed(_ id: String) -> ClockZone { .fixed(TimeZone(identifier: id)!) }

typealias Cell = (name: String, view: AnyView)

let opened = use(14, [(xcode, 5.2), (chrome, 3.1), (figma, 2.4)])
let batteries: [(String, BatteryStatus)] = [("用电池", onBattery), ("充电", charging), ("电量不足", lowBattery), ("供电不足", undersupplied), ("接着电源", full)]
let clocks: [(String, ClockGauge)] = [
    ("白天", here), ("夜里", clock(night)), ("别的城市", clock(afternoon, fixed("Asia/Tokyo"))), ("没有城市", clock(afternoon, fixed("GMT"))),
    ("极夜", clock(at("2026-12-21T11:00:00Z"), fixed("Arctic/Longyearbyen"))), ("极昼", clock(at("2026-06-21T11:00:00Z"), fixed("Arctic/Longyearbyen"))),
    ("南半球，长名字", clock(afternoon, fixed("America/Argentina/Buenos_Aires"))),
]
let quotas: [(String, QuotaBoard)] = [
    ("都够用", board(enough)), ("一家用得比时间快", board(fast)), ("一家用完", board(usedUp)), ("读数旧了", board(old)), ("一家没登录", board(signedOut)),
    ("都没读到", board([:])), ("只有两家", board(enough, [.claude, .codex])), ("只有一家", board(enough, [.claude])),
]

let loads: [(String, LoadStatus?)] = [
    ("平时", easy), ("CPU 很高", load(96, 62)), ("内存吃紧", load(38, 91, short: true)), ("CPU 占满", load(100, 78)), ("很闲，针和读数挨着", load(22, 24)),
    ("读不到内存", load(38, nil)), ("没读到", nil),
]
let networks: [(String, NetStatus?)] = [
    ("Wi-Fi", surfing), ("有线，不到 1 MB/s", online(0.34, 0.012, .wired)), ("经代理或 VPN", online(86, 24, .wifi(bars: 3), tunneled: true)),
    ("有线，经代理或 VPN", online(1.2, 1.1, .wired, tunneled: true)), ("没有流量，信号弱", online(0, 0, .wifi(bars: 1))), ("断网", .offline), ("没读到", nil),
]

/// The middle, then the left and the right seat, then the smallest on either side.
func states<State>(_ states: [(String, State)], _ module: Module, _ panel: (State, [Module], Module) -> AnyView) -> [[Cell]] {
    let at = five.firstIndex(of: module)!
    func focus(_ steps: Int) -> Module { five[(at + steps + 5) % 5] }
    return [states.map { ($0.0, panel($0.1, [module], module)) },
            states.map { ("左 · " + $0.0, panel($0.1, five, focus(1))) }, states.map { ("右 · " + $0.0, panel($0.1, five, focus(-1))) },
            states.map { ("最左 · " + $0.0, panel($0.1, five, focus(2))) }, states.map { ("最右 · " + $0.0, panel($0.1, five, focus(-2))) }]
}

/// One pulse at six moments.
func film(_ name: String, _ panel: (Double) -> AnyView) -> [Cell] {
    [0.2, 0.5, 0.8, 1.1, 1.4, 1.7].map { (moment: Double) in ("\(name) \(moment) 秒", panel(moment)) }
}

let sheets: [(String, [[Cell]])] = [
    ("panel", [[("打开时：时钟在中间", panel())], [("额度在中间", panel(focus: .quota))], [("网络在中间", panel(focus: .network))],
               [("负载在中间", panel(focus: .load))], [("电池在中间", panel(focus: .battery))]]),
    ("panel-load", states(loads, .load) { load, modules, focus in panel(modules, focus: focus, load: load) }),
    ("panel-network", states(networks, .network) { network, modules, focus in panel(modules, focus: focus, network: network) }),
    ("panel-battery", states(batteries, .battery) { status, modules, focus in panel(modules, focus: focus, status) }),
    ("panel-clock", states(clocks, .clock) { clock, modules, focus in panel(modules, focus: focus, clock: clock) }),
    ("panel-quota", states(quotas, .quota) { board, modules, focus in panel(modules, focus: focus, quota: board) }),
    ("panel-open", [
        [("某家的各个窗口", panel(focus: .quota, drill: .parts(.claude), quota: board(windows))), ("五个窗口", panel(focus: .quota, drill: .parts(.claude), quota: board(manyWindows)))],
        [("谁在用电", panel(focus: .battery, drill: .use, onBattery, use: opened)),
         ("谁在用电，接着电", panel(focus: .battery, drill: .use, undersupplied, use: use(52, [(xcode, 31), (chrome, 0.4), (figma, 0.1)])))],
        [("还没量到", panel(focus: .battery, drill: .use, charging, use: use(17, []))),
         ("应用都很省", panel(focus: .battery, drill: .use, onBattery, use: use(14, [(xcode, 0.3), (chrome, 0.2), (figma, 0.1)])))],
        [("谁在占 CPU", panel(focus: .load, drill: .cpu, cpuUse: cpuUse(38, [(xcode, 1.8), (chrome, 0.9), (figma, 0.4)]))),
         ("CPU 很闲", panel(focus: .load, drill: .cpu, load: load(3, 20), cpuUse: cpuUse(3, [(xcode, 0.1), (chrome, 0.03)])))],
        [("选时区", picker(.system, "", width: 612)), ("搜「东京」", picker(fixed("Asia/Tokyo"), "东京", width: 612))],
        [("四项", panel([.quota, .network, .clock, .load])), ("三项", panel([.network, .clock, .battery]))],
        [("只开两项", panel([.clock, .battery])), ("点了小圈", panel([.clock, .battery], focus: .clock))],
        [("额度＋时钟", panel([.quota, .clock])), ("额度＋电池", panel([.quota, .battery]))],
        [("只开时钟", panel([.clock])), ("只开电池", panel([.battery])), ("只开额度", panel([.quota]))],
    ]),
    ("panel-pulse", [
        film("充电") { panel([.battery], charging, moment: $0) },
        film("用电池") { panel([.battery], onBattery, moment: $0) },
        film("谁在用电") { panel([.battery], drill: .use, onBattery, use: opened, moment: $0) },
    ]),
]

func write(_ view: some View, _ name: String) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let out = CommandLine.arguments[1] + "/\(name).png"
    let rep = NSBitmapImageRep(cgImage: renderer.cgImage!).converting(to: .sRGB, renderingIntent: .default)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print(out)
}

for (name, rows) in sheets {
    // Light over dark: side by side the widest would pass what an image can hold.
    let sheet = VStack(alignment: .leading, spacing: 0) {
        ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
            VStack(alignment: .leading, spacing: 24) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(rows[r].indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(rows[r][i].name).font(.system(size: 11)).foregroundStyle(.gray)
                                rows[r][i].view
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme == .light ? Color(red: 0.78, green: 0.77, blue: 0.75) : Color(red: 0.34, green: 0.34, blue: 0.36))
            .environment(\.colorScheme, scheme)
        }
    }
    write(sheet, name)
}

// The README's pictures (docs/images).
write(panel().environment(\.colorScheme, .light), "readme-clock")
write(panel(focus: .battery).environment(\.colorScheme, .light), "readme-battery")
write(panel(focus: .quota).environment(\.colorScheme, .dark), "readme-quota")
write(panel(focus: .network).environment(\.colorScheme, .dark), "readme-network")
write(panel(focus: .load).environment(\.colorScheme, .light), "readme-load")
