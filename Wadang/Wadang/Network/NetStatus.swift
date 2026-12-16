import Foundation

/// A speed as it is shown: whole KB/s below 1 MB/s, then in MB/s and from 1000 of those in GB/s,
/// tenths below 10 and whole above. Decimal units, as in Activity Monitor.
nonisolated struct NetSpeed: Equatable, Sendable {
    /// Rounded to what is shown, so a speed only changes when its figure does.
    let bytesPerSecond: Double

    init(_ bytesPerSecond: Double) {
        let b = max(0, bytesPerSecond), kilobytes = (b / 1e3).rounded()
        guard kilobytes >= 1000 else { self.bytesPerSecond = kilobytes * 1e3; return }
        let unit = (b / 1e6).rounded() < 1000 ? 1e6 : 1e9, tenths = (b / unit * 10).rounded()
        self.bytesPerSecond = tenths < 100 ? tenths / 10 * unit : (b / unit).rounded() * unit
    }

    private var scale: (size: Double, unit: String) {
        bytesPerSecond < 1e6 ? (1e3, "KB/s") : bytesPerSecond < 1e9 ? (1e6, "MB/s") : (1e9, "GB/s")
    }
    var figure: String {
        let amount = bytesPerSecond / scale.size
        return scale.size == 1e3 || amount >= 10 ? "\(Int(amount.rounded()))" : String(format: "%.1f", amount)
    }
    var unit: String { scale.unit }

    /// Its place on the window's scale, 0 to 1: each tenfold is as high as the next, from 10 KB/s to 1 GB/s.
    var share: Double { Self.share(bytesPerSecond) }
    static func share(_ bytesPerSecond: Double) -> Double { min(1, max(0, (log10(max(bytesPerSecond, 1)) - 4) / 5)) }
}

/// The network now: nil while nothing is known yet.
nonisolated enum NetStatus: Equatable, Sendable {
    case offline
    case online(Link, down: NetSpeed, up: NetSpeed)

    /// How the Mac is connected.
    struct Link: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// With the signal in arcs lit, 1 to 3.
            case wifi(bars: Int)
            case wired
        }
        var kind: Kind
        /// Through a VPN or a proxy.
        var isTunneled = false
    }

    var isOffline: Bool { self == .offline }
}

/// What the system says about the way out, and what it means.
nonisolated struct NetRoute: Equatable, Sendable {
    enum Medium: Equatable, Sendable { case wifi, wired, other }
    struct Interface: Equatable, Sendable {
        let name: String
        let medium: Medium
        /// A port or a radio of this Mac, not a tunnel, a bridge or a virtual machine's network.
        var isPhysical: Bool { medium != .other || NetRoute.isPhysical(name) }
    }

    /// Whether the system has a way out at all.
    let isSatisfied: Bool
    /// What it would use, first choice first: a VPN's tunnel comes before the port it runs over.
    let interfaces: [Interface]

    static func isPhysical(_ name: String) -> Bool { name.hasPrefix("en") }

    /// The port or radio in use; nil with none. A tunnel can stay up after the cable is pulled, so a
    /// way out with nothing under it is no connection, unless a port still has an `addressed` network
    /// (some VPNs hide the port they run over). `radios` are the names of the Wi-Fi ones.
    func medium(addressed: [String], radios: Set<String>) -> Medium? {
        guard isSatisfied else { return nil }
        if let first = interfaces.first(where: \.isPhysical) { return first.medium == .wifi ? .wifi : .wired }
        return addressed.first(where: Self.isPhysical).map { radios.contains($0) ? .wifi : .wired }
    }

    var isThroughTunnel: Bool { interfaces.first.map { !$0.isPhysical } ?? false }
}

/// Bytes per second over a sliding window, from each interface's cumulative counters.
nonisolated struct NetMeter: Sendable {
    struct Bytes: Equatable, Sendable {
        var down: UInt64
        var up: UInt64
    }

    private var window: SlidingWindow<(down: Double, up: Double)>
    private var last: [String: Bytes] = [:]

    init(window: TimeInterval = 10) {
        self.window = SlidingWindow(length: window)
    }

    /// An interface counts from the second time it is seen; a counter that went back (the interface
    /// came up anew, or ran over) adds nothing this time.
    mutating func add(_ counters: [String: Bytes], at time: TimeInterval) {
        var sum = window.last?.value ?? (down: 0, up: 0)
        for (name, now) in counters {
            guard let before = last[name] else { continue }
            if now.down >= before.down { sum.down += Double(now.down - before.down) }
            if now.up >= before.up { sum.up += Double(now.up - before.up) }
        }
        window.add(sum, at: time)
        last = counters
    }

    var speed: (down: Double, up: Double)? {
        guard let first = window.first, let last = window.last, last.time > first.time else { return nil }
        let seconds = last.time - first.time
        return ((last.value.down - first.value.down) / seconds, (last.value.up - first.value.up) / seconds)
    }
}

nonisolated enum NetText {
    static func accessibility(_ status: NetStatus?) -> String {
        switch status {
        case nil: return "网络"
        case .offline: return "网络：没有连接"
        case .online(let link, let down, let up):
            let kind = link.kind == .wired ? "有线" : "Wi-Fi"
            return "网络：\(kind)\(link.isTunneled ? "，经代理或 VPN" : "")，下行 \(down.figure) \(down.unit)，上行 \(up.figure) \(up.unit)"
        }
    }
}
