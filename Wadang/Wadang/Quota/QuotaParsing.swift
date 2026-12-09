import Foundation

/// Reads what each provider's tool or service returns. Decoding is lenient: unknown fields are
/// ignored, a window with missing figures is dropped, and nil means there is nothing to show
/// rather than a wrong number.
nonisolated enum QuotaParsing {
    // MARK: Antigravity — `agy usage --json`

    enum AntigravityResult: Equatable, Sendable {
        case quota(ProviderQuota)
        /// The tool ran a prompt instead of the usage command: an older `agy` that took "usage" for
        /// a prompt. It must not be asked again, since a prompt spends quota.
        case notUsage
        case unreadable
    }

    /// `{"status": "SUCCESS", "command": {"name": "usage", "data": {"groups": [{"name", "buckets":
    /// [{"window": "5h" | "weekly", "remaining_fraction", "reset_time"?, "disabled"?}]}]}}}`
    static func antigravity(_ data: Data) -> AntigravityResult {
        guard let root = jsonObject(data) else { return .unreadable }
        guard let command = root["command"] as? [String: Any], command["name"] as? String == "usage" else {
            // Only a reply that shows a prompt ran stops the asking; an error (offline, signed out)
            // is tried again at the next refresh.
            let turns = number(root["num_turns"]) ?? 0, conversation = root["conversation_id"] as? String ?? ""
            return turns > 0 || !conversation.isEmpty ? .notUsage : .unreadable
        }
        guard root["status"] as? String == "SUCCESS",
              let groups = (command["data"] as? [String: Any])?["groups"] as? [[String: Any]] else { return .unreadable }
        let parts: [QuotaPool] = groups.compactMap { group in
            guard let name = group["name"] as? String, let buckets = group["buckets"] as? [[String: Any]] else { return nil }
            let windows: [QuotaWindow] = buckets.compactMap { bucket in
                guard bucket["disabled"] as? Bool != true,
                      let length = (bucket["window"] as? String).flatMap(antigravityWindow),
                      let fraction = number(bucket["remaining_fraction"]) else { return nil }
                return QuotaWindow(length: length, remaining: fraction, resetsAt: date(bucket["reset_time"]))
            }
            return windows.isEmpty ? nil : QuotaPool(name: groupName(name), windows: windows)
        }
        return parts.isEmpty ? .unreadable : .quota(ProviderQuota(provider: .antigravity, own: nil, parts: parts))
    }

    private static func antigravityWindow(_ id: String) -> TimeInterval? {
        switch id.lowercased() {
        case "5h": QuotaWindow.fiveHours
        case "weekly": QuotaWindow.week
        case "daily": 86400
        default: nil
        }
    }

    /// "Gemini Models" → "Gemini", "Claude and GPT models" → "Claude 与 GPT".
    static func groupName(_ raw: String) -> String {
        var words = raw.split(separator: " ").map(String.init)
        if words.count > 1, words.last?.lowercased() == "models" { words.removeLast() }
        return words.map { $0.lowercased() == "and" ? "与" : $0 }.joined(separator: " ")
    }

    // MARK: Codex — `codex app-server`, `account/rateLimits/read`

    enum CodexResult: Equatable, Sendable {
        case quota(ProviderQuota)
        /// The server answered with an error or no limits: not signed in with ChatGPT.
        case unavailable
        case unreadable
    }

    /// The JSON-RPC line answering request `id`, among the notifications the server also sends.
    static func codexResponse(_ output: Data, id: Int) -> [String: Any]? {
        for line in output.split(separator: UInt8(ascii: "\n")) {
            guard let message = jsonObject(Data(line)), (message["id"] as? NSNumber)?.intValue == id,
                  message["method"] == nil else { continue }
            return message
        }
        return nil
    }

    /// `{"result": {"rateLimits": {"limitId", "primary": {"usedPercent", "windowDurationMins",
    /// "resetsAt"}, "secondary": …}, "rateLimitsByLimitId": {id: snapshot}}}`. Limits other than
    /// the main one (a model with its own cap) become parts under it.
    static func codex(_ message: [String: Any]) -> CodexResult {
        if message["error"] != nil { return .unavailable }
        guard let result = message["result"] as? [String: Any] else { return .unreadable }
        let main = result["rateLimits"] as? [String: Any]
        let mainID = main?["limitId"] as? String
        let own = main.flatMap { codexPool($0, name: QuotaProvider.codex.name) }
        let others = (result["rateLimitsByLimitId"] as? [String: Any] ?? [:])
            .filter { $0.key != mainID }
            .sorted { $0.key < $1.key }
            .compactMap { key, value -> QuotaPool? in
                guard let snapshot = value as? [String: Any] else { return nil }
                return codexPool(snapshot, name: snapshot["limitName"] as? String ?? key)
            }
            // Without an id the main limit can only be told by its figures.
            .filter { mainID != nil || $0.windows != own?.windows }
        let quota = ProviderQuota(provider: .codex, own: own, parts: own == nil ? [] : others)
        return quota.isEmpty ? .unavailable : .quota(quota)
    }

    private static func codexPool(_ snapshot: [String: Any], name: String) -> QuotaPool? {
        let windows: [QuotaWindow] = ["primary", "secondary"].compactMap { key in
            guard let window = snapshot[key] as? [String: Any],
                  let used = number(window["usedPercent"]),
                  let minutes = number(window["windowDurationMins"]), minutes > 0 else { return nil }
            let reset = number(window["resetsAt"]).map { Date(timeIntervalSince1970: $0) }
            return QuotaWindow(length: minutes * 60, remaining: 1 - used / 100, resetsAt: reset)
        }
        return windows.isEmpty ? nil : QuotaPool(name: name, windows: windows)
    }

    // MARK: Claude — `GET /api/oauth/usage`

    /// `{"five_hour": {"utilization", "resets_at"}, "seven_day": {…}, "limits": [{"kind":
    /// "weekly_scoped", "percent", "resets_at", "scope": {"model": {"display_name"}}}]}`. Fields
    /// with other names are ignored. A model's own weekly cap becomes a part under the overall one.
    static func claude(_ data: Data) -> ProviderQuota? {
        guard let root = jsonObject(data) else { return nil }
        let limits = root["limits"] as? [[String: Any]] ?? []
        var windows: [QuotaWindow] = [("five_hour", QuotaWindow.fiveHours), ("seven_day", QuotaWindow.week)].compactMap { key, length in
            guard let window = root[key] as? [String: Any],
                  let used = number(window["utilization_precise"]) ?? number(window["utilization"]) else { return nil }
            return QuotaWindow(length: length, remaining: 1 - used / 100, resetsAt: date(window["resets_at"]))
        }
        if windows.isEmpty {
            // Older or newer answers may carry only the list.
            windows = [("session", QuotaWindow.fiveHours), ("weekly_all", QuotaWindow.week)].compactMap { kind, length in
                limits.first { $0["kind"] as? String == kind }.flatMap { claudeLimit($0, length: length) }
            }
        }
        let parts: [QuotaPool] = limits.compactMap { limit in
            guard limit["kind"] as? String == "weekly_scoped",
                  let model = ((limit["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String,
                  let window = claudeLimit(limit, length: QuotaWindow.week) else { return nil }
            return QuotaPool(name: model, windows: [window])
        }
        guard !windows.isEmpty else { return nil }
        return ProviderQuota(provider: .claude, own: QuotaPool(name: QuotaProvider.claude.name, windows: windows), parts: parts)
    }

    private static func claudeLimit(_ limit: [String: Any], length: TimeInterval) -> QuotaWindow? {
        guard let used = number(limit["percent_precise"]) ?? number(limit["percent"]) else { return nil }
        return QuotaWindow(length: length, remaining: 1 - used / 100, resetsAt: date(limit["resets_at"]))
    }

    /// Seconds to wait from a 429's `Retry-After`: either seconds or an HTTP date.
    static func retryAfter(_ value: String?, now: Date) -> TimeInterval? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds = Double(value) { return max(0, seconds) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: value).map { max(0, $0.timeIntervalSince(now)) }
    }

    // MARK: helpers

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { return object }
        // A notice printed around the JSON: take the outermost braces.
        guard let start = data.firstIndex(of: UInt8(ascii: "{")), let end = data.lastIndex(of: UInt8(ascii: "}")),
              start < end else { return nil }
        return try? JSONSerialization.jsonObject(with: data[start...end]) as? [String: Any]
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            // JSON true and false arrive as NSNumber too.
            guard CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { return nil }
            return number.doubleValue
        }
        if let text = value as? String { return Double(text) }
        return nil
    }

    /// ISO 8601, with or without fractional seconds (Python's six digits included).
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle()) { return date }
        return nil
    }
}
