import Foundation
import Testing
@testable import Wadang

/// Griffith Observatory, whose published table (US Naval Observatory data) the times come from.
private let griffith = GeoPoint(latitude: 34.1184, longitude: -118.3004)
/// 2026-12-03 00:00 in Los Angeles.
private let december3 = Date(timeIntervalSince1970: 1_796_284_800)

/// When the moon rises and sets during the day starting at `start`, in Los Angeles time.
private func moonCrossings(from start: Date) -> (rise: String, set: String) {
    var rise = "—", set = "—"
    var previous = Moon.altitude(at: start, at: griffith)
    for minute in 1...1440 {
        let t = start.addingTimeInterval(Double(minute) * 60)
        let a = Moon.altitude(at: t, at: griffith)
        let time = ClockText.time(t, in: TimeZone(identifier: "America/Los_Angeles")!)
        if previous < Moon.horizon, a >= Moon.horizon { rise = time }
        if previous >= Moon.horizon, a < Moon.horizon { set = time }
        previous = a
    }
    return (rise, set)
}

private func minutes(_ hm: String) -> Int {
    let p = hm.split(separator: ":").compactMap { Int($0) }
    return p.count == 2 ? p[0] * 60 + p[1] : -1000
}

struct MoonTests {
    @Test(arguments: [(0, "01:43", "13:21"), (21, "17:44", "07:48")])
    func moonriseAndMoonsetMatchPublishedTimes(daysAfter: Int, rise: String, set: String) {
        let found = moonCrossings(from: december3.addingTimeInterval(Double(daysAfter) * 86400))
        #expect(abs(minutes(found.rise) - minutes(rise)) <= 6, "rise \(found.rise)")
        #expect(abs(minutes(found.set) - minutes(set)) <= 6, "set \(found.set)")
    }

    @Test func phaseFollowsNewAndFullMoon() {
        // New moon 2026-12-09 00:51 UTC, full moon 2026-12-24 01:28 UTC.
        let new = Moon.look(at: Date(timeIntervalSince1970: 1_796_777_460), at: griffith)
        let full = Moon.look(at: Date(timeIntervalSince1970: 1_798_075_680), at: griffith)
        #expect(new.illumination < 0.01)
        #expect(full.illumination > 0.99)
        let firstQuarter = Moon.look(at: december3.addingTimeInterval(13 * 86400), at: griffith)
        #expect(firstQuarter.waxing)
        #expect(firstQuarter.illumination > 0.3 && firstQuarter.illumination < 0.8)
        #expect(!Moon.look(at: december3.addingTimeInterval(25 * 86400), at: griffith).waxing)
    }
}
