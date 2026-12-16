import Foundation

/// What one block of the panel says at a moment.
nonisolated struct BlockFace: Equatable, Sendable {
    enum Figure: Equatable, Sendable {
        case number(String)
        /// Nothing read.
        case dash
        /// No connection, in words, on a torn eave.
        case torn
    }

    enum Tone: Sendable {
        case plain
        /// It wants a look: the whole block turns red.
        case alert
        /// Not read, or read too long ago.
        case faint
    }

    let block: Block
    var tone = Tone.plain
    var figure = Figure.dash
    var name: String
    /// A second line: the app behind the figure, cut short where it must be, and its own amount.
    var leader: Leader?
    /// The reading on the window's scale, 0 to 1; nil when nothing rises in it.
    var level: Double?
    /// The upload for the network; what will be left in half an hour for a battery losing charge.
    var second: Double?
    /// What would be left of the quota had use kept pace with time.
    var pace: Double?
    var isOnPower = false
    var link: NetStatus.Link?
    /// What a click opens; nil when there is nothing to open.
    var opens: PanelList.Kind?
    var spoken: String

    struct Leader: Equatable, Sendable {
        let name: String
        let amount: String
    }
}

nonisolated extension BlockFace {
    /// The load: the CPU, or the memory pressure when it is the memory that is short. `use` is who
    /// is behind it.
    static func load(_ status: LoadStatus?, use: AppUse?) -> BlockFace {
        guard let status else { return BlockFace(block: .load, tone: .faint, name: LoadStatus.Part.cpu.title, spoken: LoadText.accessibility(nil)) }
        let part = status.shown, percent = status.percent(part)
        let leader = use.flatMap { use -> Leader? in
            switch part {
            case .cpu: return use.cpu(of: status.cpu).first { !$0.isRest }.map { Leader(name: $0.name, amount: $0.figure) }
            case .memory: return use.memory().first.map { Leader(name: $0.name, amount: "\($0.figure) GB") }
            }
        }
        return BlockFace(block: .load, tone: status.needsAttention(part) ? .alert : .plain, figure: .number("\(percent)"), name: part.title, leader: leader,
                         level: Double(percent) / 100, opens: .load(part),
                         spoken: [LoadText.accessibility(status), leader.map { "\($0.name) \($0.amount)" }].compactMap { $0 }.joined(separator: "，"))
    }

    static func network(_ status: NetStatus?) -> BlockFace {
        let spoken = NetText.accessibility(status)
        switch status {
        case nil: return BlockFace(block: .network, tone: .faint, name: "", spoken: spoken)
        case .offline: return BlockFace(block: .network, tone: .alert, figure: .torn, name: "", spoken: spoken)
        case .online(let link, let down, let up):
            return BlockFace(block: .network, figure: .number(down.figure), name: "↓ \(down.unit)", level: down.share, second: up.share, link: link, spoken: spoken)
        }
    }

    static func battery(_ status: BatteryStatus) -> BlockFace {
        // Only when losing charge: on the charger, the list says when it will be full.
        let left = status.forecast < -0.01 ? status.level + status.forecast : nil
        return BlockFace(block: .battery, tone: status.needsAttention ? .alert : .plain, figure: .number("\(status.percent)"), name: "电池", level: status.level, second: left,
                         isOnPower: status.connected, opens: .battery,
                         spoken: [BatteryText.accessibility(status), left.map { "半小时后剩 \(QuotaText.percent($0))%" }].compactMap { $0 }.joined(separator: "，"))
    }

    static func quota(_ board: QuotaBoard, now: Date) -> BlockFace {
        let spoken = QuotaText.accessibility(board.segments)
        guard let segment = QuotaBoard.tightest(board.segments, at: now), let window = segment.window else {
            return BlockFace(block: .quota, tone: .faint, name: "额度", spoken: spoken)
        }
        return BlockFace(block: .quota, tone: segment.stale ? .faint : window.needsAttention(at: now) ? .alert : .plain, figure: .number(QuotaText.percent(window.remaining)),
                         name: segment.name, level: window.isEmpty ? 0 : window.remaining, pace: window.pace(at: now), opens: .quota,
                         spoken: [spoken, window.pace(at: now).map { "\(segment.name) 按时间该剩 \(QuotaText.percent($0))%" }].compactMap { $0 }.joined(separator: "，"))
    }
}

/// The time and the city whose time it is.
nonisolated struct ClockFace: Equatable, Sendable {
    let time: String
    let city: String

    init(time: String, city: String) { (self.time, self.city) = (time, city) }
    init(_ date: Date, zone: ClockZone) {
        let zone = zone.resolved()
        self.init(time: ClockText.time(date, in: zone), city: ClockText.city(zone, at: date))
    }
}
