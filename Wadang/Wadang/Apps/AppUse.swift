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

/// Use per group from the kernel's cumulative per-process counters, averaged over a sliding window
/// like the Mac's own figures: watts from CPU energy in nanojoules, cores from CPU time in nanoseconds.
nonisolated struct AppUseMeter: Sendable {
    let window: TimeInterval
    private var snapshots: [(time: TimeInterval, counts: [ProcessKey: UInt64])] = []
    private var groups: [ProcessKey: AppGroup] = [:]

    init(window: TimeInterval = 10) {
        self.window = window
    }

    /// Processes the meter has not grouped yet; the caller resolves them before `add`.
    func ungrouped(_ keys: some Sequence<ProcessKey>) -> [ProcessKey] {
        keys.filter { groups[$0] == nil }
    }

    mutating func add(_ counts: [ProcessKey: UInt64], groups new: [ProcessKey: AppGroup], at time: TimeInterval) {
        groups.merge(new) { _, latest in latest }
        snapshots.append((time, counts))
        // Keep the newest snapshot that is at least a window old, as the start of the window.
        while snapshots.count > 2, time - snapshots[1].time >= window {
            snapshots.removeFirst()
        }
        let live = Set(counts.keys)
        groups = groups.filter { live.contains($0.key) }
    }

    mutating func reset() {
        snapshots.removeAll()
        groups.removeAll()
    }

    /// Watts or cores per group over the window, highest first; empty until there are two snapshots.
    /// A process counts from its first snapshot in the window, so one that started inside the
    /// window is not missed; one that has exited drops out. Groups under `floor` are left out.
    func use(floor: Double = 0) -> [(group: AppGroup, amount: Double)] {
        guard let latest = snapshots.last, snapshots.count >= 2 else { return [] }
        var totals: [AppGroup: Double] = [:]
        for (key, end) in latest.counts {
            guard let group = groups[key],
                  let first = snapshots.dropLast().first(where: { $0.counts[key] != nil }),
                  let start = first.counts[key], end >= start, latest.time > first.time
            else { continue }
            totals[group, default: 0] += Double(end - start) / 1e9 / (latest.time - first.time)
        }
        return totals.filter { $0.value >= floor }
            .map { (group: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
    }
}
