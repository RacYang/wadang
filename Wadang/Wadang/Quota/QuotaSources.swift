import Foundation

/// What one refresh of one provider came to.
nonisolated enum QuotaOutcome: Equatable, Sendable {
    case read(ProviderQuota)
    /// Not installed or not signed in: the provider is not shown.
    case unavailable
    /// Could not read it this time: the last reading stays, and turns stale as it ages.
    case failed
}

/// Antigravity, through its own CLI: `agy usage --json` answers from the account's quota without
/// running a prompt. Versions before the command existed would take "usage" for a prompt and spend
/// quota, so each `agy` binary is checked once for a version that has it.
actor AntigravitySource {
    static let firstWithUsage = AppVersion("1.5.27")!
    private var checked: (key: String, usable: Bool)?

    func fetch(home: String, path: String?) async -> QuotaOutcome {
        guard let agy = ToolLocator.locate("agy", home: home, path: path) else { return .unavailable }
        let key = Self.identity(of: agy)
        if checked?.key != key {
            guard let usable = await Self.hasUsage(agy, home: home) else { return .failed }
            checked = (key, usable)
        }
        guard checked?.usable == true else { return .unavailable }
        let env = Command.environment(for: agy, home: home, adding: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true", "NO_COLOR": "1"])
        guard let data = try? await Command.run(agy, ["usage", "--json"], environment: env, timeout: 40) else { return .failed }
        switch QuotaParsing.antigravity(data) {
        case .quota(let quota): return .read(quota)
        case .notUsage:
            checked = (key, false)
            return .unavailable
        case .unreadable: return .failed
        }
    }

    /// The binary's path and modification time, so an update is checked again.
    private nonisolated static func identity(of url: URL) -> String {
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)[.modificationDate] as? Date)
        return "\(url.path)@\(modified?.timeIntervalSince1970 ?? 0)"
    }

    /// Nil when the version could not be read this time.
    private nonisolated static func hasUsage(_ agy: URL, home: String) async -> Bool? {
        let env = Command.environment(for: agy, home: home, adding: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"])
        guard let data = try? await Command.run(agy, ["--version"], environment: env, timeout: 15),
              let text = String(data: data, encoding: .utf8) else { return nil }
        guard let version = text.split(whereSeparator: \.isWhitespace).last.flatMap({ AppVersion(String($0)) }) else { return false }
        return version >= firstWithUsage
    }
}

/// Codex, through its own app server: `account/rateLimits/read` over JSON-RPC on stdio. Codex
/// keeps its own sign-in and renews it; nothing of it is read here.
nonisolated enum CodexSource {
    static func fetch(home: String, path: String?, appVersion: String) async -> QuotaOutcome {
        guard let codex = ToolLocator.locate("codex", home: home, path: path) else { return .unavailable }
        let requests: [[String: Any]] = [
            ["jsonrpc": "2.0", "id": 1, "method": "initialize",
             "params": ["clientInfo": ["name": "wadang", "title": "Wadang", "version": appVersion]]],
            ["jsonrpc": "2.0", "method": "initialized"],
            ["jsonrpc": "2.0", "id": 2, "method": "account/rateLimits/read"],
        ]
        var input = Data()
        for request in requests {
            guard let line = try? JSONSerialization.data(withJSONObject: request) else { return .failed }
            input.append(line)
            input.append(UInt8(ascii: "\n"))
        }
        let env = Command.environment(for: codex, home: home)
        guard let output = try? await Command.run(codex, ["app-server", "--listen", "stdio://"], environment: env,
                                                  input: input, timeout: 30,
                                                  until: { QuotaParsing.codexResponse($0, id: 2) != nil }),
              let response = QuotaParsing.codexResponse(output, id: 2) else { return .failed }
        switch QuotaParsing.codex(response) {
        case .quota(let quota): return .read(quota)
        case .unavailable: return .unavailable
        case .unreadable: return .failed
        }
    }
}

/// Claude, the way Orca does it (the user's choice, 2026-12-08): Claude Code's access token from
/// the keychain and the usage endpoint behind claude.ai's usage page. Read-only: the token is never
/// refreshed, written or logged. A refused token is not sent again; Claude Code puts a new one in
/// the keychain the next time it runs. Rate limiting is respected with a growing pause. A keychain
/// item that could not be read (a Mac whose keychain asks before handing it over, or says no) is
/// not asked for again until the app restarts, so no prompt comes back every few minutes.
actor ClaudeSource {
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    private static let firstPause: TimeInterval = 5 * 60
    private static let longestPause: TimeInterval = 60 * 60

    private let session: URLSession
    private let userAgent: String
    private var refusedToken: Int?
    private var notBefore: Date?
    private var pause = ClaudeSource.firstPause
    private var keychainRefused = false

    init(appVersion: String) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration)
        userAgent = "Wadang/\(appVersion)"
    }

    func fetch(now: Date) async -> QuotaOutcome {
        if let notBefore, now < notBefore { return .failed }
        guard !keychainRefused else { return .failed }
        let credentials: ClaudeCredentials
        switch await ClaudeKeychain.read() {
        case .found(let found): credentials = found
        case .missing: return .unavailable
        case .unreadable:
            keychainRefused = true
            return .failed
        }
        let tokenKey = credentials.accessToken.hashValue
        guard !credentials.isExpired(at: now), tokenKey != refusedToken else { return .failed }

        var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        switch http.statusCode {
        case 200:
            pause = Self.firstPause
            return QuotaParsing.claude(data).map(QuotaOutcome.read) ?? .failed
        case 401, 403:
            refusedToken = tokenKey
            return .failed
        case 429:
            let wait = QuotaParsing.retryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: now) ?? pause
            notBefore = now.addingTimeInterval(min(Self.longestPause, max(60, wait)))
            pause = min(Self.longestPause, pause * 2)
            return .failed
        default:
            return .failed
        }
    }
}
