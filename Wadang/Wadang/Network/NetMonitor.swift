import CoreWLAN
import Darwin
import Foundation
import Network
import Observation
import SystemConfiguration

/// The system's public figures on its interfaces. No privileges and no location permission: the
/// network's name is never read.
nonisolated enum NetReader {
    /// The 64-bit counters of this Mac's own ports and radios. A VPN's bytes also pass through the
    /// port it runs over, so counting tunnels too would double them.
    static func counters() -> [String: NetMeter.Bytes]? {
        var mib = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        // Room for an interface that comes up between the two calls.
        length += 4096
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }
        var result: [String: NetMeter.Bytes] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let end = min(offset + Int(header.ifm_msglen), length)
                    if let name = linkName(raw[offset..<end].dropFirst(MemoryLayout<if_msghdr2>.size)), NetRoute.isPhysical(name) {
                        result[name] = .init(down: info.ifm_data.ifi_ibytes, up: info.ifm_data.ifi_obytes)
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return result
    }

    /// The name in the link address that follows an interface's figures. Asking for it by number
    /// (`if_indextoname`) reads the whole list again for each interface.
    private static func linkName(_ address: Slice<UnsafeRawBufferPointer>) -> String? {
        guard let nameStart = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data), address.count > nameStart else { return nil }
        let bytes = UnsafeRawBufferPointer(rebasing: address)
        guard bytes[1] == UInt8(AF_LINK) else { return nil }
        // sdl_len, sdl_family, sdl_index (2), sdl_type, sdl_nlen
        let count = Int(bytes[5])
        guard count > 0, nameStart + count <= bytes.count else { return nil }
        return String(decoding: bytes[nameStart..<nameStart + count], as: UTF8.self)
    }

    /// The running interfaces with an address beyond their own link.
    static func addressed() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var names: [String] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry = entry?.pointee, let address = entry.ifa_addr, entry.ifa_flags & UInt32(IFF_RUNNING) != 0 else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                // 169.254: the Mac gave itself one because nothing answered.
                if ip >> 16 != 0xA9FE { names.append(String(cString: entry.ifa_name)) }
            case AF_INET6:
                let first = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr.__u6_addr.__u6_addr8 }
                if !(first.0 == 0xFE && first.1 & 0xC0 == 0x80) { names.append(String(cString: entry.ifa_name)) }
            default: break
            }
        }
        return names
    }

    /// The names of this Mac's Wi-Fi radios.
    static let radios: Set<String> = Set(((SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? [])
        .filter { SCNetworkInterfaceGetInterfaceType($0) == kSCNetworkInterfaceTypeIEEE80211 }
        .compactMap { SCNetworkInterfaceGetBSDName($0) as String? })

    /// A proxy set in the system's network settings, by hand or by a proxy app.
    static func usesProxy() -> Bool {
        guard let settings = SCDynamicStoreCopyProxies(nil) as? [String: Any] else { return false }
        return [kSCPropNetProxiesHTTPEnable, kSCPropNetProxiesHTTPSEnable, kSCPropNetProxiesSOCKSEnable, kSCPropNetProxiesProxyAutoConfigEnable]
            .contains { (settings[$0 as String] as? Int) == 1 }
    }

    /// Wi-Fi's arcs to light, 1 to 3; all of them when the signal cannot be read.
    static func wifiBars() -> Int { bars(signal: CWWiFiClient.shared().interface()?.rssiValue() ?? 0) }

    /// From the signal in dBm: 0 stands for no reading.
    static func bars(signal: Int) -> Int { signal >= -60 ? 3 : signal >= -72 ? 2 : 1 }
}

/// Follows the network while it is shown: the system tells at once when the connection changes, and
/// the speeds are read every two seconds.
@MainActor
@Observable
final class NetMonitor {
    private(set) var status: NetStatus?

    /// The panel is open: what only it shows (the signal, whether through a proxy) is read too.
    @ObservationIgnored var isWatched = false {
        didSet { if isWatched, !oldValue { readDetails() } }
    }

    @ObservationIgnored private var meter = NetMeter()
    @ObservationIgnored private var route: NetRoute?
    @ObservationIgnored private var details = Details()
    @ObservationIgnored private var isReadingDetails = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var path: NWPathMonitor?

    private nonisolated struct Details: Sendable {
        var usesProxy = false
        var bars = 3
    }

    var isActive: Bool {
        get { timer != nil }
        set {
            guard newValue != isActive else { return }
            timer?.invalidate()
            path?.cancel()
            (timer, path, route, status) = (nil, nil, nil, nil)
            meter = NetMeter()
            if newValue { start() }
        }
    }

    private func start() {
        let path = NWPathMonitor()
        path.pathUpdateHandler = { [weak self, weak path] update in
            let route = NetRoute(update)
            Task { @MainActor in
                guard let self, let path, self.path === path else { return }
                self.route = route
                self.publish()
                self.readDetails()
            }
        }
        path.start(queue: DispatchQueue(label: "app.racoo.Wadang.network", qos: .utility))
        self.path = path
        sample()
        timer = .sampling { [weak self] in
            self?.sample()
            self?.readDetails()
        }
    }

    private func sample() {
        if let counters = NetReader.counters() { meter.add(counters, at: ProcessInfo.processInfo.systemUptime) } else { meter = NetMeter() }
        publish()
    }

    private func publish() {
        let next = read()
        if next != status { status = next }
    }

    private func read() -> NetStatus? {
        guard let route else { return nil }
        guard let medium = medium(of: route) else { return .offline }
        guard let speed = meter.speed else { return nil }
        let link = NetStatus.Link(kind: medium == .wifi ? .wifi(bars: details.bars) : .wired, isTunneled: route.isThroughTunnel || details.usesProxy)
        return .online(link, down: NetSpeed(speed.down), up: NetSpeed(speed.up))
    }

    private func medium(of route: NetRoute) -> NetRoute.Medium? {
        // Looking the addresses up is only worth it when the route does not say.
        route.interfaces.contains(where: \.isPhysical) ? route.medium(addressed: [], radios: []) : route.medium(addressed: NetReader.addressed(), radios: NetReader.radios)
    }

    /// Off the main thread: these ask other processes. One at a time, so that when those are slow to
    /// answer the questions do not pile up; the next sample asks again.
    private func readDetails() {
        guard isWatched, isActive, !isReadingDetails else { return }
        let wifi = route.flatMap(medium) == .wifi
        isReadingDetails = true
        Task {
            details = await Task.detached(priority: .userInitiated) {
                Details(usesProxy: NetReader.usesProxy(), bars: wifi ? NetReader.wifiBars() : 3)
            }.value
            isReadingDetails = false
            publish()
        }
    }
}

nonisolated extension NetRoute {
    init(_ path: NWPath) {
        self.init(isSatisfied: path.status == .satisfied, interfaces: path.availableInterfaces.map {
            Interface(name: $0.name, medium: $0.type == .wifi ? .wifi : $0.type == .wiredEthernet ? .wired : .other)
        })
    }
}
