import Foundation
import Testing
@testable import Wadang

/// 2026-12-02 22:05:30 UTC.
private let instant = Date(timeIntervalSince1970: 1_796_249_130)

/// The minutes after `from` (within a day) at which the sun crosses the horizon, rising and setting.
private func crossings(_ place: GeoPoint, from: Date) -> (rise: Date?, set: Date?) {
    var rise: Date?, set: Date?
    var previous = Sun.altitude(at: from, at: place)
    for minute in 1...1440 {
        let t = from.addingTimeInterval(Double(minute) * 60)
        let a = Sun.altitude(at: t, at: place)
        if previous < Sun.horizon, a >= Sun.horizon { rise = t }
        if previous >= Sun.horizon, a < Sun.horizon { set = t }
        previous = a
    }
    return (rise, set)
}

private func local(_ date: Date?, _ id: String) -> String {
    date.map { ClockText.time($0, in: TimeZone(identifier: id)!) } ?? "—"
}

private func minutes(_ hm: String) -> Int {
    let p = hm.split(separator: ":").compactMap { Int($0) }
    return p.count == 2 ? p[0] * 60 + p[1] : -1000
}

struct ZoneLocationsTests {
    @Test func readsISO6709AsZoneTabWritesIt() throws {
        let la = try #require(ZoneLocations.coordinates("+340308-1181434"))
        #expect(abs(la.latitude - 34.0522) < 0.001)
        #expect(abs(la.longitude - -118.2428) < 0.001)
        let shanghai = try #require(ZoneLocations.coordinates("+3114+12128"))
        #expect(abs(shanghai.latitude - 31.2333) < 0.001)
        #expect(abs(shanghai.longitude - 121.4667) < 0.001)
        #expect(ZoneLocations.coordinates("garbage") == nil)
        #expect(ZoneLocations.coordinates("+3114") == nil)
    }

    @Test func aliasesTakeTheirTargetsPlace() {
        let table = ZoneLocations.table(
            zoneTab: "# comment\nIN\t+2232+08822\tAsia/Kolkata\nGB\t+513030-0000731\tEurope/London\n",
            links: "R X 1 2 -\nL Asia/Kolkata Asia/Calcutta\nL Nowhere/Missing Asia/Gone\n")
        #expect(table["Asia/Calcutta"] == table["Asia/Kolkata"])
        #expect(table["Asia/Calcutta"] != nil)
        #expect(table["Asia/Gone"] == nil)
        #expect(table.count == 3)
    }

    /// Reads the system's own tables, so it also fails if the sandbox ever hides them.
    @Test func everyZoneWithACityHasAPlace() {
        let missing = TimeZone.knownTimeZoneIdentifiers.filter {
            ZoneLocations.location(of: TimeZone(identifier: $0)!) == nil
        }
        #expect(missing == ["GMT"])
    }
}

struct SunTests {
    /// Published times for 2–3 December 2026 (to the minute), with a three-minute allowance for the
    /// low-precision formulae and the city's coordinates standing for the whole zone.
    @Test(arguments: [
        ("America/Los_Angeles", "06:42", "16:44"),
        ("Asia/Tokyo", "06:34", "16:28"),
        ("Europe/London", "07:46", "15:55"),
    ])
    func sunriseAndSunsetMatchPublishedTimes(id: String, rise: String, set: String) throws {
        let zone = TimeZone(identifier: id)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.startOfDay(for: instant)
        let place = try #require(ZoneLocations.location(of: zone))
        let found = crossings(place, from: start)
        #expect(abs(minutes(local(found.rise, id)) - minutes(rise)) <= 3)
        #expect(abs(minutes(local(found.set, id)) - minutes(set)) <= 3)
    }

    @Test func noonAltitudeIsNinetyMinusLatitudePlusDeclination() throws {
        // Los Angeles at solar noon in early December: 90 − 34.05 − 22.0 ≈ 33.9°.
        let place = try #require(ZoneLocations.location(of: TimeZone(identifier: "America/Los_Angeles")!))
        let highest = Sun.path(over: Sun.day(of: instant, in: TimeZone(identifier: "America/Los_Angeles")!), at: place, step: 60).map(\.altitude).max()!
        #expect(abs(highest - 33.9) < 0.5)
    }

    @Test func polarNightNeverRises() throws {
        let place = try #require(ZoneLocations.location(of: TimeZone(identifier: "Arctic/Longyearbyen")!))
        #expect(Sun.path(over: Sun.day(of: instant, in: TimeZone(identifier: "Arctic/Longyearbyen")!), at: place).allSatisfy { $0.altitude < Sun.horizon })
    }

    @Test func pathRunsMidnightToMidnight() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let day = Sun.day(of: instant, in: zone)
        let path = Sun.path(over: day, at: GeoPoint(latitude: 0, longitude: 0))
        #expect(path.count == 289)
        #expect(path.first!.date == day.start)
        #expect(path.last!.date == day.end)
        #expect(day.contains(instant))
        #expect(ClockText.time(day.start, in: zone) == "00:00")
    }

    @Test func dayIsTwentyFiveHoursWhenClocksGoBack() throws {
        // Los Angeles left daylight saving on 2026-11-01.
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let noon = Date(timeIntervalSince1970: 1_793_559_600)  // 2026-11-01 19:00 UTC, 11:00 there
        #expect(Sun.day(of: noon, in: zone).duration == 25 * 3600)
    }
}
