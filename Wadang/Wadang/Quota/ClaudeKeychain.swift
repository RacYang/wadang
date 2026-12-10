import Foundation

/// Claude Code's sign-in as it keeps it in the login keychain. Only the access token is read; the
/// refresh token is never touched, so Claude Code stays the only one that renews the sign-in.
/// When the token has run out, Claude Code is asked to renew it (see `ClaudeSource`).
nonisolated struct ClaudeCredentials: Sendable {
    let accessToken: String
    let expiresAt: Date?

    /// `{"claudeAiOauth": {"accessToken": …, "expiresAt": <ms since 1970>, …}}`
    static func parse(_ data: Data) -> ClaudeCredentials? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let expires = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return ClaudeCredentials(accessToken: token, expiresAt: expires)
    }

    /// A token past its expiry (with a minute to spare) would only be refused.
    func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < 60
    }
}

/// Reads Claude Code's keychain item through `/usr/bin/security`, the tool Claude Code itself
/// stores it with, so the item's access list already allows it and no prompt appears. Read-only;
/// the token stays in memory and is never written or logged.
nonisolated enum ClaudeKeychain {
    static let service = "Claude Code-credentials"
    static let tool = URL(fileURLWithPath: "/usr/bin/security")

    enum Reading: Sendable {
        case found(ClaudeCredentials)
        /// No such item: Claude Code is not signed in on this Mac.
        case missing
        /// The keychain would not hand the item over, or took so long that it is likely asking the
        /// user: asking again would only bring the prompt back.
        case refused
        /// The item could not be read or understood this time.
        case unreadable
    }

    static func read(timeout: TimeInterval = 10) async -> Reading {
        do {
            let data = try await Command.run(tool, ["find-generic-password", "-s", service, "-w"],
                                             environment: ProcessInfo.processInfo.environment, timeout: timeout)
            return ClaudeCredentials.parse(data).map(Reading.found) ?? .unreadable
        } catch Command.Failure.exited(44) {
            // errSecItemNotFound
            return .missing
        } catch Command.Failure.exited, Command.Failure.timedOut {
            return .refused
        } catch {
            return .unreadable
        }
    }
}
