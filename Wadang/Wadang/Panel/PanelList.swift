import Foundation

/// The list a click opens in place of the right half of the panel: it answers what its block's
/// figure asks.
nonisolated struct PanelList: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Who uses the CPU, or who holds the memory.
        case load(LoadStatus.Part)
        case battery
        case quota
        /// Each window of one provider.
        case provider(QuotaProvider)
        case zones

        /// One step back; nil is the panel.
        var back: Kind? {
            if case .provider = self { .quota } else { nil }
        }
    }

    struct Row: Equatable, Sendable {
        let name: String
        /// Nil when there is nothing to show.
        let figure: String?
        var unit: String?
        /// How far the strip comes out, 0 to 1.
        var share = 0.0
        var tone = Tone.strip
        var pace: Double?
        var opens: Kind?
        /// More for VoiceOver.
        var note: String?

        enum Tone: Sendable {
            case strip
            /// Not one of those the list is about.
            case rest
            case alert
        }
    }

    /// Where the power comes from and goes to.
    struct Flow: Equatable, Sendable {
        /// Watts; nil off the charger.
        let supply: Double?
        let use: Double?
        let isShort: Bool
    }

    let kind: Kind
    let title: String
    var figure: String?
    /// Under the title.
    var note: String?
    /// Only for VoiceOver.
    var state: String?
    var flow: Flow?
    var rows: [Row] = []
    /// Which of the four its strips are coloured like.
    var block: Block
}

nonisolated extension PanelList {
    static func load(_ part: LoadStatus.Part, _ status: LoadStatus, use: AppUse?) -> PanelList {
        func other(_ part: LoadStatus.Part) -> Row? {
            guard part == .cpu || status.memory != nil else { return nil }
            return Row(name: part.title, figure: "\(status.percent(part))", share: Double(status.percent(part)) / 100,
                       tone: status.needsAttention(part) ? .alert : .rest, opens: .load(part))
        }
        switch part {
        case .cpu:
            let rows = (use?.cpu(of: status.cpu) ?? []).map { Row(name: $0.name, figure: $0.figure, share: $0.share, tone: $0.isRest ? .rest : .strip) }
            return PanelList(kind: .load(.cpu), title: "谁在占 CPU", rows: rows + [other(.memory)].compactMap { $0 }, block: .load)
        case .memory:
            let rows = (use?.memory() ?? []).map { Row(name: $0.name, figure: $0.figure, unit: "GB", share: $0.share) }
            return PanelList(kind: .load(.memory), title: "谁占着内存", rows: rows + [other(.cpu)].compactMap { $0 }, block: .load)
        }
    }

    static func battery(_ status: BatteryStatus, use: AppUse?) -> PanelList {
        let supply = status.connected ? status.adapterWatts.flatMap { $0 >= 0.5 ? $0 : nil } : nil
        let rows = status.loadWatts.flatMap { watts in use?.power(of: watts) } ?? []
        return PanelList(kind: .battery, title: "电池", figure: "\(status.percent)", note: BatteryText.time(status), state: status.label.map(BatteryText.label),
                         flow: Flow(supply: supply, use: status.loadWatts, isShort: status.isUndersupplied),
                         rows: rows.map { Row(name: $0.name, figure: $0.figure, share: $0.share, tone: $0.isRest ? .rest : .strip) }, block: .battery)
    }

    static func quota(_ board: QuotaBoard, now: Date) -> PanelList {
        PanelList(kind: .quota, title: "额度", rows: zip(board.providers, board.segments).map { provider, segment in
            row(segment, now: now, opens: board.expandable.contains(provider) ? .provider(provider) : nil)
        }, block: .quota)
    }

    static func provider(_ provider: QuotaProvider, _ board: QuotaBoard, now: Date) -> PanelList? {
        board.parts[provider].map { parts in
            PanelList(kind: .provider(provider), title: provider.name, rows: parts.prefix(maxRows).map { row($0, now: now) }, block: .quota)
        }
    }

    static let maxRows = 6

    private static func row(_ segment: QuotaBoard.Segment, now: Date, opens: Kind? = nil) -> Row {
        guard let window = segment.window else { return Row(name: segment.name, figure: nil) }
        return Row(name: segment.name, figure: QuotaText.percent(window.remaining), share: window.isEmpty ? 0 : window.remaining,
                   tone: segment.stale ? .rest : window.needsAttention(at: now) ? .alert : .strip, pace: window.pace(at: now), opens: opens, note: segment.note)
    }
}

// MARK: VoiceOver

nonisolated extension PanelList {
    var spokenTitle: String {
        let power = flow.map { flow in
            [flow.supply.map { "供电 \(Int($0.rounded())) 瓦" }, flow.use.map { "用电 \(Int($0.rounded())) 瓦" }].compactMap { $0 }.joined(separator: "，")
        }
        return [title, figure.map { "\($0)%" }, state, note, power].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "，")
    }
}

nonisolated extension PanelList.Row {
    var spoken: String {
        guard let figure else { return "\(name)，没有读数" }
        return ["\(name) \(figure)\(unit.map { " \($0)" } ?? "")", pace.map { "按时间该剩 \(QuotaText.percent($0))%" }, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "，")
    }
}
