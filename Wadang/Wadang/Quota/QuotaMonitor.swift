import Foundation

/// The readings kept between refreshes. A failed refresh keeps the last reading (it turns stale as
/// it ages); a provider found not installed or signed out is dropped.
nonisolated struct QuotaLedger: Equatable, Sendable {
    private(set) var readings: [QuotaProvider: QuotaReading] = [:]

    /// Forgets the providers no longer shown.
    mutating func keep(_ providers: [QuotaProvider]) {
        readings = readings.filter { providers.contains($0.key) }
    }

    mutating func apply(_ outcome: QuotaOutcome, for provider: QuotaProvider, at now: Date) {
        switch outcome {
        case .read(let quota): readings[provider] = quota.isEmpty ? nil : QuotaReading(quota: quota, readAt: now)
        case .unavailable: readings[provider] = nil
        case .failed: break
        }
    }
}

/// Which providers the quota item shows, saved. At least one always stays: the last one cannot be
/// taken away.
nonisolated enum QuotaChoice {
    static let defaultsKey = "quotaProviders"

    /// The saved choice in ring order; all three when nothing (or nothing known) is saved.
    static func load(from defaults: UserDefaults) -> [QuotaProvider] {
        let saved = Set((defaults.stringArray(forKey: defaultsKey) ?? []).compactMap(QuotaProvider.init(rawValue:)))
        let shown = QuotaProvider.allCases.filter(saved.contains)
        return shown.isEmpty ? QuotaProvider.allCases : shown
    }

    static func save(_ providers: [QuotaProvider], to defaults: UserDefaults) {
        defaults.set(providers.map(\.rawValue), forKey: defaultsKey)
    }

    /// `providers` with `provider` added or taken away; taking away the last one changes nothing.
    static func toggled(_ providers: [QuotaProvider], _ provider: QuotaProvider) -> [QuotaProvider] {
        if providers.contains(provider) {
            return providers.count > 1 ? providers.filter { $0 != provider } : providers
        }
        return QuotaProvider.allCases.filter { providers.contains($0) || $0 == provider }
    }
}

/// Refreshes the providers shown every 5 minutes, at launch, on wake and when the panel opens, each
/// on its own so a slow one (Antigravity's CLI takes about 6 s) does not hold the others back. A
/// provider not shown is never asked, and nothing is asked while the quota is not on the menu bar.
@MainActor
@Observable
final class QuotaMonitor {
    static let interval: TimeInterval = 5 * 60
    /// Opening the panel refreshes only readings older than this.
    static let openGap: TimeInterval = 60

    private(set) var ledger = QuotaLedger()
    /// The providers shown, in ring order; saved. One taken away is forgotten, one added is read at once.
    var providers: [QuotaProvider] {
        didSet {
            guard providers != oldValue else { return }
            QuotaChoice.save(providers, to: defaults)
            ledger.keep(providers)
            refresh(olderThan: Self.openGap)
        }
    }
    /// Whether the quota is on the menu bar; off it, nothing is read.
    var isActive = true {
        didSet { if isActive, !oldValue { refresh(olderThan: Self.openGap) } }
    }
    /// When the last ask came back, however it went: what is shown also moves with time (a window
    /// whose reset has passed is full again), so the menu bar is redrawn then too.
    private(set) var settledAt = Date.distantPast

    @ObservationIgnored private var inFlight: Set<QuotaProvider> = []
    @ObservationIgnored private var lastAttempt: [QuotaProvider: Date] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let antigravity = AntigravitySource()
    @ObservationIgnored private let claude: ClaudeSource
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let home = FileManager.default.homeDirectoryForCurrentUser.path
    @ObservationIgnored private let defaults: UserDefaults

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        providers = QuotaChoice.load(from: defaults)
        appVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        claude = ClaudeSource(appVersion: appVersion)
    }

    func start() {
        refresh()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Asks every provider shown and not already being asked whose last attempt is older than `gap`.
    func refresh(olderThan gap: TimeInterval = 0) {
        guard isActive else { return }
        let now = Date.now
        for provider in providers where !inFlight.contains(provider) {
            if let last = lastAttempt[provider], now.timeIntervalSince(last) < gap { continue }
            inFlight.insert(provider)
            lastAttempt[provider] = now
            Task {
                let outcome = await fetch(provider)
                // Taken away while it was being asked: the answer is not kept.
                if providers.contains(provider) { ledger.apply(outcome, for: provider, at: .now) }
                inFlight.remove(provider)
                settledAt = .now
            }
        }
    }

    private func fetch(_ provider: QuotaProvider) async -> QuotaOutcome {
        let path = ProcessInfo.processInfo.environment["PATH"]
        switch provider {
        case .claude: return await claude.fetch(home: home, path: path, now: .now)
        case .codex: return await CodexSource.fetch(home: home, path: path, appVersion: appVersion)
        case .antigravity: return await antigravity.fetch(home: home, path: path)
        }
    }
}
