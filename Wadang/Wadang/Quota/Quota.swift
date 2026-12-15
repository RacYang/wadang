import Foundation

/// One limit window of an AI subscription: how much is left and when it fills up again.
nonisolated struct QuotaWindow: Equatable, Sendable {
    static let fiveHours: TimeInterval = 5 * 3600
    static let week: TimeInterval = 7 * 86400

    /// How long the window runs, in seconds.
    let length: TimeInterval
    /// Share left, 0...1.
    let remaining: Double
    /// When it is full again; nil when nothing has been used and no reset is pending.
    let resetsAt: Date?

    init(length: TimeInterval, remaining: Double, resetsAt: Date?) {
        self.length = length
        self.remaining = min(1, max(0, remaining))
        self.resetsAt = resetsAt
    }

    /// Shows as 100%.
    var isFull: Bool { remaining >= 0.995 }
    /// Shows as 0%.
    var isEmpty: Bool { remaining < 0.005 }

    /// The window as it stands at `now`: once its reset has passed it is full again, whatever an
    /// older reading said.
    func current(at now: Date) -> QuotaWindow {
        guard let resetsAt, resetsAt <= now else { return self }
        return QuotaWindow(length: length, remaining: 1, resetsAt: nil)
    }

    /// The share that would be left now had use been spread evenly up to the reset.
    func pace(at now: Date) -> Double? {
        guard !isFull, let resetsAt else { return nil }
        return min(1, max(0, resetsAt.timeIntervalSince(now) / length))
    }

    /// Using it faster than time passes, by more than a sliver.
    func isBehind(at now: Date) -> Bool {
        guard let pace = pace(at: now) else { return false }
        return remaining < pace - 0.02
    }

    /// Worth a look first: used up, or going faster than time.
    func needsAttention(at now: Date) -> Bool { isEmpty || isBehind(at: now) }

    /// How much it needs watching, lower first: an empty window (nothing can be used until it
    /// refills, the longer the wait the lower) comes before all others, then left minus what should
    /// be left. Nil for a full window, which needs no watching at all.
    func standing(at now: Date) -> Double? {
        guard !isFull else { return nil }
        if isEmpty { return -1 - (pace(at: now) ?? 1) }
        return remaining - (pace(at: now) ?? 1)
    }

    /// Orders windows by `standing`, full ones last.
    static func needsWatching(at now: Date) -> (QuotaWindow, QuotaWindow) -> Bool {
        { ($0.standing(at: now) ?? .infinity) < ($1.standing(at: now) ?? .infinity) }
    }
}

/// A quota of its own with its windows (say, every 5 hours and every week).
nonisolated struct QuotaPool: Equatable, Sendable {
    /// For a part of a provider's quota, its name ("Gemini", "Fable"); the provider's own pool uses
    /// the provider's name.
    let name: String
    let windows: [QuotaWindow]

    /// The window that most needs watching, as it stands at `now`; a full one only when all are.
    func shown(at now: Date) -> QuotaWindow? {
        windows.map { $0.current(at: now) }.min(by: QuotaWindow.needsWatching(at: now))
    }
}

nonisolated enum QuotaProvider: String, CaseIterable, Sendable {
    case claude, codex, antigravity

    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }
}

/// Everything one provider reports. A provider either has a quota of its own with optional parts
/// under it (Claude: all models, plus Fable's own weekly cap) or only parts (Antigravity's model
/// groups).
nonisolated struct ProviderQuota: Equatable, Sendable {
    let provider: QuotaProvider
    let own: QuotaPool?
    let parts: [QuotaPool]

    var isEmpty: Bool { own == nil && parts.isEmpty }

    /// The shown window that most needs watching among the provider's pools, for the menu bar and
    /// the provider's line while its parts are not shown.
    func tightest(at now: Date) -> QuotaWindow? {
        tightestWithPart(at: now)?.window
    }

    /// The same, with the part's name when it is one of the parts (nil for the provider's own).
    /// On a tie the provider's own comes first.
    func tightestWithPart(at now: Date) -> (part: String?, window: QuotaWindow)? {
        let own = own.flatMap { $0.shown(at: now) }.map { (part: String?.none, window: $0) }
        let parts = parts.compactMap { pool in pool.shown(at: now).map { (part: String?.some(pool.name), window: $0) } }
        let order = QuotaWindow.needsWatching(at: now)
        return ([own].compactMap { $0 } + parts).min { order($0.window, $1.window) }
    }
}
