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

    @Test func itIsDayByTheSunOrWithoutACityByTheClock() throws {
        func isUp(_ iso: String, _ id: String) throws -> Bool { Sun.isUp(at: try Date(iso, strategy: .iso8601), in: try #require(TimeZone(identifier: id))) }
        // Los Angeles, December 2: 06:42 to 16:44.
        #expect(try isUp("2026-12-02T22:05:00Z", "America/Los_Angeles") && !isUp("2026-12-03T01:05:00Z", "America/Los_Angeles"))
        #expect(try !isUp("2026-12-02T11:00:00Z", "Arctic/Longyearbyen") && isUp("2026-06-21T23:00:00Z", "Arctic/Longyearbyen"))
        #expect(try isUp("2026-12-02T12:00:00Z", "GMT") && !isUp("2026-12-02T18:00:00Z", "GMT"))
    }
}
