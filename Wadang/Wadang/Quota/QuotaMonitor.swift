import Foundation

/// The readings kept between refreshes. A failed refresh keeps the last reading (it turns stale as
/// it ages); a provider found not installed or signed out is dropped.
nonisolated struct QuotaLedger: Equatable, Sendable {
    private(set) var readings: [QuotaProvider: QuotaReading] = [:]

    mutating func apply(_ outcome: QuotaOutcome, for provider: QuotaProvider, at now: Date) {
        switch outcome {
        case .read(let quota): readings[provider] = quota.isEmpty ? nil : QuotaReading(quota: quota, readAt: now)
        case .unavailable: readings[provider] = nil
        case .failed: break
        }
    }
}

/// Refreshes the three providers every 5 minutes, at launch, on wake and when the card opens, each
/// on its own so a slow one (Antigravity's CLI takes about 6 s) does not hold the others back.
@MainActor
@Observable
final class QuotaMonitor {
    static let interval: TimeInterval = 5 * 60
    /// Opening the card refreshes only readings older than this.
    static let openGap: TimeInterval = 60

    private(set) var ledger = QuotaLedger()
    /// Providers still being asked for the first time since launch.
    private(set) var firstRound = Set(QuotaProvider.allCases)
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

    init(bundle: Bundle = .main) {
        appVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        claude = ClaudeSource(appVersion: appVersion)
    }

    var isLoading: Bool { ledger.readings.isEmpty && !firstRound.isEmpty }

    func start() {
        refresh()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Asks every provider not already being asked whose last attempt is older than `gap`.
    func refresh(olderThan gap: TimeInterval = 0) {
        let now = Date.now
        for provider in QuotaProvider.allCases where !inFlight.contains(provider) {
            if let last = lastAttempt[provider], now.timeIntervalSince(last) < gap { continue }
            inFlight.insert(provider)
            lastAttempt[provider] = now
            Task {
                let outcome = await fetch(provider)
                ledger.apply(outcome, for: provider, at: .now)
                inFlight.remove(provider)
                firstRound.remove(provider)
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
