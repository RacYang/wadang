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

/// Claude: Claude Code's access token from the keychain and the usage endpoint behind claude.ai's
/// usage page. The token is only read here: never refreshed, written or logged. Claude Code renews
/// it only while it runs from the command line (Claude Code in the Claude app signs in its own
/// way), so when the token has run out or been refused, Claude Code is asked to renew its own
/// sign-in by running `claude mcp list` (see `ClaudeRenewal`), and the keychain is read again.
/// Rate limiting is respected with a growing pause. A keychain that will not hand the item over
/// (one that asks first, or says no) is not asked again until the app restarts, so no prompt comes
/// back every few minutes.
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
    private var renewal = ClaudeRenewal()

    init(appVersion: String) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration)
        userAgent = "Wadang/\(appVersion)"
    }

    func fetch(home: String, path: String?, now: Date) async -> QuotaOutcome {
        if let notBefore, now < notBefore { return .failed }
        guard !keychainRefused else { return .failed }
        var credentials: ClaudeCredentials
        switch await readKeychain() {
        case .found(let found): credentials = found
        case .missing: return .unavailable
        case .stop: return .failed
        }
        if isSpent(credentials, at: now) {
            guard renewal.isDue(at: now),
                  let claude = ToolLocator.locate("claude", home: home, path: path) else { return .failed }
            await Self.askToRenew(claude, home: home)
            guard case .found(let renewed) = await readKeychain(), !isSpent(renewed, at: .now) else {
                renewal.tried(at: now, renewed: false)
                return .failed
            }
            renewal.tried(at: now, renewed: true)
            credentials = renewed
        }
        let tokenKey = credentials.accessToken.hashValue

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

    private enum Keychain { case found(ClaudeCredentials), missing, stop }

    private func readKeychain() async -> Keychain {
        switch await ClaudeKeychain.read() {
        case .found(let found): return .found(found)
        case .missing: return .missing
        case .refused:
            keychainRefused = true
            return .stop
        case .unreadable: return .stop
        }
    }

    /// Run out, or already refused by the endpoint: sending it again would only be refused.
    private func isSpent(_ credentials: ClaudeCredentials, at now: Date) -> Bool {
        credentials.isExpired(at: now) || credentials.accessToken.hashValue == refusedToken
    }

    /// Listing the MCP servers includes the claude.ai connectors, which needs a live sign-in, so
    /// Claude Code renews its own when it has run out, the way it does before any request. No
    /// prompt is run and no quota is spent; it takes about 15 s, as it also checks the user's MCP
    /// servers. What it prints is not read.
    private nonisolated static func askToRenew(_ claude: URL, home: String) async {
        let env = Command.environment(for: claude, home: home, adding: ["DISABLE_AUTOUPDATER": "1"])
        _ = try? await Command.run(claude, ["mcp", "list"], environment: env,
                                   directory: URL(fileURLWithPath: home), timeout: 90)
    }
}

/// When Claude Code may be asked to renew its sign-in: at most once an hour, and after an attempt
/// that brought no fresh token (Claude Code signed out, or its sign-in ended), half as often each
/// time, down to once every 8 hours.
nonisolated struct ClaudeRenewal: Sendable {
    static let firstGap: TimeInterval = 60 * 60
    static let longestGap: TimeInterval = 8 * 60 * 60

    private(set) var notBefore: Date?
    private var gap = ClaudeRenewal.firstGap

    func isDue(at now: Date) -> Bool {
        notBefore.map { now >= $0 } ?? true
    }

    mutating func tried(at now: Date, renewed: Bool) {
        if renewed { gap = Self.firstGap }
        notBefore = now.addingTimeInterval(gap)
        if !renewed { gap = min(Self.longestGap, gap * 2) }
    }
}
