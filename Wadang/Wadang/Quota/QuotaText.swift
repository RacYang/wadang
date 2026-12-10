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

    /// A row's note, the same two parts in every state: which window, then when it fills up or
    /// that it is full ("每周 · 4 天 14 小时后回满", "每周 · 已满").
    static func note(_ window: QuotaWindow, now: Date) -> String {
        let which = windowName(window.length)
        if window.isFull { return "\(which) · 已满" }
        guard let resetsAt = window.resetsAt else { return which }
        return "\(which) · \(refill(in: resetsAt.timeIntervalSince(now)))"
    }

    /// A row whose reading is old says how old, in place of the reset.
    static func readAge(_ seconds: TimeInterval) -> String {
        let m = max(1, Int(seconds / 60))
        if m < 60 { return "\(m) 分钟前更新" }
        if m < 1440 { return "\(m / 60) 小时前更新" }
        return "\(m / 1440) 天前更新"
    }

    static func accessibility(_ lines: [QuotaBoard.Line], now: Date) -> String {
        let spoken = lines.compactMap { line -> String? in
            guard let window = line.window else { return nil }
            let name = line.tag.map { "\(line.name) \($0)" } ?? line.name
            return "\(name) 剩 \(percent(window.remaining))%，\(line.note)"
        }
        return spoken.isEmpty ? "AI 额度" : "AI 额度：" + spoken.joined(separator: "；")
    }
}
