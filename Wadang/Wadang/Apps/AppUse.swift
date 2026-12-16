import Foundation

/// One process across samples: a pid can be reused, so it is paired with the process start time.
nonisolated struct ProcessKey: Hashable, Sendable {
    let pid: Int32
    let start: UInt64
}

/// Who a process's use is shown under.
nonisolated enum AppGroup: Hashable, Sendable {
    /// An app bundle, by the path of its outermost `.app`.
    case app(String)
    /// A tool outside any app and outside the system (for example a Homebrew service), by its name.
    case tool(String)
    /// Part of macOS, not shown on its own: it falls into the rest of the Mac's use.
    case system
}

/// What the reader knows of a process when deciding its group.
nonisolated struct ProcessFacts: Sendable {
    let parent: Int32
    /// The executable's path; empty when it could not be read.
    let path: String
}

nonisolated enum AppGrouping {
    /// The outermost `.app` in an executable path, so helpers inside an app's bundle
    /// (`Google Chrome.app/…/Google Chrome Helper (Renderer).app/…`) count for the app itself.
    static func outermostApp(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else {
            return path.hasSuffix(".app") ? path : nil
        }
        return String(path[..<range.lowerBound]) + ".app"
    }

    static let systemPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"]

    /// A process inside an app counts for that app. Otherwise it counts for the nearest ancestor
    /// inside an app (a command run in Terminal counts for Terminal, a build for Xcode); without
    /// one it is part of the system, or a tool of its own.
    static func group(of pid: Int32, facts: (Int32) -> ProcessFacts?) -> AppGroup {
        guard let own = facts(pid) else { return .system }
        if let app = outermostApp(in: own.path) { return .app(app) }
        var ancestor = own.parent
        var seen: Set<Int32> = [pid]
        while ancestor > 1, seen.insert(ancestor).inserted, seen.count < 64, let next = facts(ancestor) {
            if let app = outermostApp(in: next.path) { return .app(app) }
            ancestor = next.parent
        }
        if own.path.isEmpty || systemPrefixes.contains(where: own.path.hasPrefix) { return .system }
        return .tool((own.path as NSString).lastPathComponent)
    }
}

/// What one process has used since it started, and what it holds now.
nonisolated struct ProcessUse: Equatable, Sendable {
    /// Nanoseconds on the CPU, all cores together.
    var cpuTime: UInt64 = 0
    /// Nanojoules the CPU spent on it; zero where the hardware does not report it.
    var energy: UInt64 = 0
    /// Bytes, as Activity Monitor counts them under Memory.
    var footprint: UInt64 = 0
}

/// Use per group from the kernel's per-process counters: CPU time and energy averaged over a sliding
/// window like the Mac's own figures, memory as it is now.
nonisolated struct AppUseMeter: Sendable {
    struct Amount: Equatable, Sendable {
        let group: AppGroup
        let amount: Double
    }

    enum Measure: Sendable {
        /// In cores.
        case cpu
        /// In watts.
        case power
    }

    let window: TimeInterval
    private var snapshots: [(time: TimeInterval, uses: [ProcessKey: ProcessUse])] = []
    private var groups: [ProcessKey: AppGroup] = [:]

    init(window: TimeInterval = 10) {
        self.window = window
    }

    /// Processes the meter has not grouped yet; the caller resolves them before `add`.
    func ungrouped(_ keys: some Sequence<ProcessKey>) -> [ProcessKey] {
        keys.filter { groups[$0] == nil }
    }

    mutating func add(_ uses: [ProcessKey: ProcessUse], groups new: [ProcessKey: AppGroup], at time: TimeInterval) {
        groups.merge(new) { _, latest in latest }
        snapshots.append((time, uses))
        // Keep the newest snapshot that is at least a window old, as the start of the window.
        while snapshots.count > 2, time - snapshots[1].time >= window {
            snapshots.removeFirst()
        }
        groups = groups.filter { uses[$0.key] != nil }
    }

    mutating func reset() {
        snapshots.removeAll()
        groups.removeAll()
    }

    /// Cores or watts per group over the window, highest first; empty until there are two snapshots.
    /// A process counts from its first snapshot in the window, so one that started inside the
    /// window is not missed; one that has exited drops out. Groups under `floor` are left out.
    func use(_ measure: Measure, floor: Double = 0) -> [Amount] {
        func count(_ use: ProcessUse) -> UInt64 { measure == .cpu ? use.cpuTime : use.energy }
        guard let latest = snapshots.last, snapshots.count >= 2 else { return [] }
        return totals { key, end in
            guard let first = snapshots.dropLast().first(where: { $0.uses[key] != nil }), let start = first.uses[key],
                  count(end) >= count(start), latest.time > first.time
            else { return nil }
            return Double(count(end) - count(start)) / 1e9 / (latest.time - first.time)
        }.filter { $0.amount >= floor }
    }

    /// Bytes per group at the last snapshot, most first.
    func memory() -> [Amount] { totals { Double($1.footprint) } }

    private func totals(_ amount: (ProcessKey, ProcessUse) -> Double?) -> [Amount] {
        var totals: [AppGroup: Double] = [:]
        for (key, use) in snapshots.last?.uses ?? [:] {
            if let group = groups[key], let amount = amount(key, use) { totals[group, default: 0] += amount }
        }
        return totals.map { Amount(group: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }
    }
}

/// Who uses the CPU and the power and who holds the memory, with their names: one sampling.
nonisolated struct AppUse: Equatable, Sendable {
    static let restName = "其他"
    static let shownUsers = 3
    static let shownHolders = 4

    var cores: [AppUseMeter.Amount] = []
    var watts: [AppUseMeter.Amount] = []
    var bytes: [AppUseMeter.Amount] = []
    var names: [AppGroup: String] = [:]

    /// One line of a list.
    struct Share: Equatable, Sendable {
        let name: String
        let figure: String
        /// Of the whole: the Mac's CPU, its power, its memory.
        let share: Double
        /// Everything else together: root and system processes, apps too small to list.
        var isRest = false
    }

    /// Those using the most of the Mac's CPU, which is `percent` busy, in percent of the whole Mac, and
    /// the rest. Each is rounded to what is shown of it, so that the figures add up to the Mac's own;
    /// what would show as nothing is in the rest. Empty until it has been measured.
    func cpu(of percent: Int, cores count: Int = ProcessInfo.processInfo.activeProcessorCount) -> [Share] {
        let parts = cores.map { app -> AppUseMeter.Amount in
            let share = app.amount / Double(max(1, count)) * 100
            return .init(group: app.group, amount: share >= 0.95 ? share.rounded() : (share * 10).rounded() / 10)
        }
        return shares(parts, of: Double(percent), whole: 100) { $0 >= 0.95 ? "\(Int($0.rounded()))" : Self.tenths($0) }
    }

    /// Those using the most power, in watts, and the rest of `watts`: the screen, graphics and memory
    /// as well as the processes not listed.
    func power(of total: Double) -> [Share] {
        shares(watts, of: total, whole: total) { $0 >= 9.95 ? "\(Int($0.rounded()))" : Self.tenths($0) }
    }

    /// Those holding the most memory, in GB of 2^30 bytes as Activity Monitor shows them. There is no
    /// rest: the system's own processes cannot be read.
    func memory(of physical: UInt64 = ProcessInfo.processInfo.physicalMemory) -> [Share] {
        bytes.filter { $0.group != .system && $0.amount > 0 }.prefix(Self.shownHolders).map {
            let gigabytes = $0.amount / Double(1 << 30)
            return Share(name: names[$0.group] ?? "", figure: gigabytes >= 9.95 ? "\(Int(gigabytes.rounded()))" : Self.tenths(max(0.1, gigabytes)), share: $0.amount / Double(max(1, physical)))
        }
    }

    /// The apps are measured as it happens while the Mac's total is averaged and refreshed less often,
    /// so they can add up to more than the total for a moment: then there is no rest.
    private func shares(_ parts: [AppUseMeter.Amount], of total: Double, whole: Double, _ figure: (Double) -> String) -> [Share] {
        guard !parts.isEmpty else { return [] }
        let shown = parts.filter { $0.group != .system && $0.amount > 0 }.prefix(Self.shownUsers)
        let used = shown.reduce(0) { $0 + $1.amount }, rest = total - used, whole = max(whole, used, 0.001)
        let apps = shown.map { Share(name: names[$0.group] ?? "", figure: figure($0.amount), share: $0.amount / whole) }
        return rest >= 0.05 ? apps + [Share(name: Self.restName, figure: figure(rest), share: rest / whole, isRest: true)] : apps
    }

    private static func tenths(_ amount: Double) -> String {
        let text = String(format: "%.1f", amount)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}
