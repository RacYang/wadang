import Foundation

/// Wording for the quota card and the accessibility label, kept free of view code so it can be tested.
nonisolated enum QuotaText {
    static func percent(_ share: Double) -> String {
        "\(Int((min(1, max(0, share)) * 100).rounded()))"
    }

    /// "5 小时", "每周", "每天", else the length itself.
    static func windowName(_ length: TimeInterval) -> String {
        let minutes = Int((length / 60).rounded())
        if minutes < 60 { return "\(max(1, minutes)) 分钟" }
        let hours = Int((length / 3600).rounded())
        switch hours {
        case 5: return "5 小时"
        case 24: return "每天"
        case 168: return "每周"
        default: return hours % 24 == 0 ? "\(hours / 24) 天" : "\(hours) 小时"
        }
    }

    /// "4 天 14 小时后回满", "2 小时 5 分后回满", "18 分钟后回满".
    static func refill(in seconds: TimeInterval) -> String {
        let m = max(1, Int(seconds / 60)), d = m / 1440, h = (m % 1440) / 60, mm = m % 60
        if d > 0 { return h > 0 ? "\(d) 天 \(h) 小时后回满" : "\(d) 天后回满" }
        if h > 0 { return mm > 0 ? "\(h) 小时 \(mm) 分后回满" : "\(h) 小时后回满" }
        return "\(mm) 分钟后回满"
    }

    /// A row's note: which window it shows and when that fills up, or that it is full.
    static func note(_ window: QuotaWindow, now: Date) -> String {
        if window.isFull { return "已满" }
        guard let resetsAt = window.resetsAt else { return windowName(window.length) }
        return "\(windowName(window.length)) · \(refill(in: resetsAt.timeIntervalSince(now)))"
    }

    /// A row whose reading is old says how old, in place of the reset.
    static func readAge(_ seconds: TimeInterval) -> String {
        let m = max(1, Int(seconds / 60))
        if m < 60 { return "\(m) 分钟前更新" }
        if m < 1440 { return "\(m / 60) 小时前更新" }
        return "\(m / 1440) 天前更新"
    }

    /// Under the big figure: when it runs out at this rate (only when that comes before the
    /// reset), that it has run out, else when it fills up.
    static func outlook(_ window: QuotaWindow, now: Date) -> String {
        if window.isFull { return "已满" }
        let refillText = window.resetsAt.map { refill(in: $0.timeIntervalSince(now)) }
        if window.isEmpty { return refillText.map { "已用完 · \($0)" } ?? "已用完" }
        if let dry = window.runsOut(at: now) {
            let h = dry / 3600
            if h >= 24 { return "约 \(Int((h / 24).rounded())) 天后用完" }
            if h >= 1 { return "约 \(Int(h.rounded())) 小时后用完" }
            return "约 \(max(1, Int((dry / 60).rounded()))) 分钟后用完"
        }
        return refillText ?? windowName(window.length)
    }

    /// Beside the big figure: whose quota and which window, "Antigravity · Gemini 每周".
    static func heroTitle(provider: QuotaProvider, part: String?, window: QuotaWindow) -> String {
        let whose = part.map { "\(provider.name) · \($0)" } ?? provider.name
        return "\(whose) \(windowName(window.length))"
    }

    static func accessibility(_ lines: [QuotaBoard.Line], now: Date) -> String {
        let spoken = lines.compactMap { line -> String? in
            guard let window = line.window else { return nil }
            return "\(line.name) 剩 \(percent(window.remaining))%，\(note(window, now: now))"
        }
        return spoken.isEmpty ? "AI 额度" : "AI 额度：" + spoken.joined(separator: "；")
    }
}
