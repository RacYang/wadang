import Foundation
import Testing
@testable import Wadang

struct NetMeterTests {
    private func bytes(_ down: UInt64, _ up: UInt64 = 0) -> NetMeter.Bytes { .init(down: down, up: up) }

    @Test func speedIsTheWindowsBytesOverItsTime() throws {
        var meter = NetMeter(window: 10)
        meter.add(["en0": bytes(5_000, 100), "en9": bytes(0)], at: 0)
        #expect(meter.speed == nil)
        meter.add(["en0": bytes(25_000, 2_100), "en9": bytes(4_000)], at: 2)
        let speed = try #require(meter.speed)
        #expect(speed.down == 12_000 && speed.up == 1_000)
        for i in 2...6 { meter.add(["en0": bytes(25_000, 2_100), "en9": bytes(4_000)], at: Double(i) * 2) }
        #expect(meter.speed?.down == 0)
    }

    @Test func anInterfaceThatComesAndGoesAddsNoJump() {
        var meter = NetMeter()
        meter.add(["en0": bytes(1_000_000)], at: 0)
        // A new one brings a counter that has been running, and the old one starts again from nothing.
        meter.add(["en0": bytes(500), "en9": bytes(9_000_000_000)], at: 2)
        #expect(meter.speed?.down == 0)
        meter.add(["en0": bytes(1_500), "en9": bytes(9_000_003_000)], at: 4)
        #expect(meter.speed?.down == 1_000)
    }

    @Test func thisMacsCountersAreOfItsOwnPortsOnly() throws {
        let counters = try #require(NetReader.counters())
        #expect(!counters.isEmpty && counters.keys.allSatisfy(NetRoute.isPhysical))
    }
}

struct NetSpeedTests {
    @Test func writtenInThreeFiguresAtMost() {
        func text(_ b: Double) -> String { let s = NetSpeed(b); return s.figure + " " + s.unit }
        #expect([0, 400, 12_400, 999_400].map(text) == ["0 KB/s", "0 KB/s", "12 KB/s", "999 KB/s"])
        // Rounding up to the next unit changes the unit too.
        #expect([999_600, 1_240_000, 9_940_000, 9_960_000, 86_000_000].map(text) == ["1.0 MB/s", "1.2 MB/s", "9.9 MB/s", "10 MB/s", "86 MB/s"])
        #expect(NetSpeed(12_300_000) == NetSpeed(11_900_000))
    }

    @Test func eachTenfoldIsAsLongOnTheScale() {
        let shares = [1e3, 1e4, 1e5, 1e6, 1e9, 5e9].map { NetSpeed($0).share }
        for (share, expected) in zip(shares, [0, 0, 0.2, 0.4, 1, 1]) { #expect(abs(share - expected) < 1e-9) }
    }
}

struct NetRouteTests {
    private typealias Interface = NetRoute.Interface
    private let wifi = Interface(name: "en0", medium: .wifi), cable = Interface(name: "en9", medium: .wired), tunnel = Interface(name: "utun5", medium: .other)
    private func medium(_ interfaces: [Interface], isSatisfied: Bool = true, addressed: [String] = []) -> NetRoute.Medium? {
        NetRoute(isSatisfied: isSatisfied, interfaces: interfaces).medium(addressed: addressed, radios: ["en0"])
    }

    @Test func thePortUnderATunnelIsWhatCounts() {
        #expect(medium([wifi]) == .wifi && medium([cable, wifi]) == .wired)
        #expect(medium([tunnel, tunnel, cable]) == .wired && medium([tunnel, wifi]) == .wifi)
        #expect(NetRoute(isSatisfied: true, interfaces: [tunnel, wifi]).isThroughTunnel)
        // A tunnel of the system's own that is not the way out does not count.
        #expect(!NetRoute(isSatisfied: true, interfaces: [wifi, tunnel]).isThroughTunnel)
    }

    @Test func aTunnelWithNothingUnderItIsNoConnection() {
        #expect(medium([], isSatisfied: false) == nil && medium([wifi], isSatisfied: false) == nil)
        #expect(medium([tunnel]) == nil)
        // Some VPNs hide the port they run over: then an address on one tells.
        #expect(medium([tunnel], addressed: ["utun5", "en0"]) == .wifi && medium([tunnel], addressed: ["en9"]) == .wired)
    }
}

struct NetworkIconTests {
    private func online(_ kind: NetStatus.Link.Kind, _ down: Double) -> NetStatus { .online(.init(kind: kind), down: NetSpeed(down), up: NetSpeed(0)) }
    private func lit(_ tile: MenuBarIcon.Tile) -> Int { tile.rays.count { $0 == .lit } }

    @Test func theSignIsTheConnectionAndTheRaysTheSpeedDown() {
        let fast = MenuBarIcon.Tile.network(online(.wifi(bars: 2), 1e7))
        #expect(fast.sign == .wifi && lit(fast) == 8)
        // The bottom ray tells an idle connection from none.
        #expect(MenuBarIcon.Tile.network(online(.wired, 0)).sign == .cable && lit(.network(online(.wired, 0))) == 1)
    }

    @Test func noConnectionWantsALookAndNotKnownYetDoesNot() {
        let offline = MenuBarIcon.Tile.network(.offline)
        #expect(offline.sign == .noNetwork && offline.signAccent && lit(offline) == 0)
        #expect(MenuBarIcon.Tile.network(nil) == MenuBarIcon.Tile(sign: .wifi, isFaint: true))
    }

    @Test func theMenuBarDoesNotSpeakOfTheRoute() {
        let status = NetStatus.online(.init(kind: .wired, isTunneled: true), down: NetSpeed(0), up: NetSpeed(0))
        #expect(NetText.accessibility(status, withRoute: true).contains("代理"))
        #expect(!NetText.accessibility(status, withRoute: false).contains("代理"))
    }

    @Test func theSignalInArcs() {
        // 0 is no reading.
        #expect([0, -50, -60, -61, -72, -73, -90].map(NetReader.bars) == [3, 3, 3, 2, 2, 1, 1])
    }
}
