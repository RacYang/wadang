// The states the design was drawn in, shared by the render tools.
import Foundation

func at(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
/// 14:32 in Los Angeles.
let afternoon = at("2026-12-14T22:32:00Z")
/// 22:15 in Los Angeles.
let night = at("2026-12-15T06:15:00Z")
let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

// MARK: battery

/// `watts` into the battery; `minutes` left; `forecast` the change in half an hour.
func battery(_ percent: Int, _ watts: Double, load: Double, adapter: Double? = nil, minutes: Int? = nil, forecast: Double = 0) -> BatteryStatus {
    let reading = BatteryReading(
        percent: percent, batteryWatts: watts, systemLoadWatts: load, adapterInWatts: adapter, externalConnected: adapter != nil,
        fullyCharged: percent == 100 && adapter != nil, fullEnergyWh: 72, currentEnergyWh: 0.72 * Double(percent), systemMinutesToFull: nil)
    var status = BatteryStatus(reading: reading, averagedBatteryWatts: watts, averagedLoad: load, averagedAdapter: adapter, lowPowerMode: false)
    (status.minutesRemaining, status.forecast) = (minutes, forecast)
    return status
}

let onBattery = battery(62, -14, load: 14, minutes: 400, forecast: -0.05)
let charging = battery(21, 16, load: 17, adapter: 33, minutes: 230, forecast: 0.11)
let lowBattery = battery(8, -11, load: 11, minutes: 31, forecast: -0.08)
let undersupplied = battery(47, -34, load: 52, adapter: 18, minutes: 65, forecast: -0.12)
let full = battery(100, 0, load: 12, adapter: 12)
let holding = battery(80, 0, load: 12, adapter: 12)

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

// MARK: power by app

let xcode = AppGroup.app("/Applications/Xcode.app"), chrome = AppGroup.app("/Applications/Google Chrome.app")
let figma = AppGroup.app("/Applications/Figma.app")
let appNames = [xcode: "Xcode", chrome: "Chrome", figma: "Figma"]

func use(_ load: Double, _ apps: [(AppGroup, Double)]) -> AppUse {
    AppUse(measure: .watts, ring: UseRing(load: load, apps: apps.map { (group: $0.0, amount: $0.1) }, ticks: UseScale.ticks), names: appNames)
}

// MARK: load and network

func load(_ cpu: Int, _ memory: Int?, short: Bool = false) -> LoadStatus { LoadStatus(cpu: cpu, memory: memory, memoryIsShort: short) }

/// `cores` each app uses of ten.
func cpuUse(_ percent: Int, _ apps: [(AppGroup, Double)]) -> AppUse {
    AppUse(measure: .percent, ring: AppUse.cpuRing(percent: percent, apps: apps.map { (group: $0.0, amount: $0.1) }, cores: 10), names: appNames)
}

/// Megabytes a second.
func online(_ down: Double, _ up: Double, _ kind: NetStatus.Link.Kind = .wifi(bars: 2), tunneled: Bool = false) -> NetStatus {
    .online(.init(kind: kind, isTunneled: tunneled), down: NetSpeed(down * 1e6), up: NetSpeed(up * 1e6))
}

let easy = load(38, 62), surfing = online(12, 0.8)
