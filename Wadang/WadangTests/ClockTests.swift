import Foundation
import Testing
@testable import Wadang

private func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }

/// 2026-12-02 22:05:30 UTC.
private let instant = Date(timeIntervalSince1970: 1_796_249_130)

struct ClockTextTests {
    @Test func timeIsTwentyFourHourAndZeroPadded() {
        #expect(ClockText.time(instant, in: zone("UTC")) == "22:05")
        #expect(ClockText.time(instant, in: zone("Asia/Tokyo")) == "07:05")
        #expect(ClockText.time(instant, in: zone("America/Los_Angeles")) == "14:05")
        #expect(ClockText.time(instant, in: zone("Asia/Kolkata")) == "03:35")
    }

    @Test func daylightSavingShiftsTheTime() {
        // 2026-07-01 12:00 UTC: Los Angeles is on PDT (UTC−7).
        let summer = Date(timeIntervalSince1970: 1_782_907_200)
        #expect(ClockText.time(summer, in: zone("America/Los_Angeles")) == "05:00")
        #expect(ClockText.offset(zone("America/Los_Angeles"), at: summer) == "GMT-7")
        #expect(ClockText.offset(zone("America/Los_Angeles"), at: instant) == "GMT-8")
    }

    @Test func cityNamesAreChineseAndCitylessZonesShowTheOffset() {
        #expect(ClockText.city(zone("Asia/Tokyo"), at: instant) == "东京")
        #expect(ClockText.city(zone("America/Los_Angeles"), at: instant) == "洛杉矶")
        #expect(ClockText.city(zone("Etc/GMT+5"), at: instant) == "GMT-5")
        #expect(ClockText.city(zone("GMT"), at: instant) == "GMT")
    }

    @Test func offsetsKeepHalfAndQuarterHours() {
        #expect(ClockText.offset(zone("Asia/Kolkata"), at: instant) == "GMT+5:30")
        #expect(ClockText.offset(zone("Asia/Kathmandu"), at: instant) == "GMT+5:45")
        #expect(ClockText.offset(zone("America/St_Johns"), at: instant) == "GMT-3:30")
        #expect(ClockText.offset(zone("UTC"), at: instant) == "GMT")
    }

    @Test func differenceRelativeToReference() {
        let la = zone("America/Los_Angeles"), tokyo = zone("Asia/Tokyo")
        #expect(ClockText.minutesAhead(tokyo, of: la, at: instant) == 17 * 60)
        #expect(ClockText.minutesAhead(la, of: tokyo, at: instant) == -17 * 60)
    }
}

struct ClockZoneTests {
    private let scratch = ScratchDefaults()
    private func defaults() -> UserDefaults { scratch.defaults }

    @Test func nothingSavedFollowsTheSystem() {
        #expect(ClockZone.load(from: defaults()) == .system)
    }

    @Test func choiceSurvivesSaveAndLoad() {
        let store = defaults()
        ClockZone.fixed(zone("Asia/Tokyo")).save(to: store)
        #expect(ClockZone.load(from: store) == .fixed(zone("Asia/Tokyo")))
        ClockZone.system.save(to: store)
        #expect(ClockZone.load(from: store) == .system)
        #expect(store.string(forKey: ClockZone.defaultsKey) == nil)
    }

    @Test func unknownSavedZoneFallsBackToTheSystem() {
        let store = defaults()
        store.set("Mars/Olympus_Mons", forKey: ClockZone.defaultsKey)
        #expect(ClockZone.load(from: store) == .system)
    }

    @Test func resolvedUsesTheSystemZoneOnlyWhenFollowing() {
        let system = zone("Europe/Paris")
        #expect(ClockZone.system.resolved(system: system) == system)
        #expect(ClockZone.fixed(zone("Asia/Tokyo")).resolved(system: system) == zone("Asia/Tokyo"))
    }
}

struct ClockScheduleTests {
    @Test func nextRedrawIsTheNextWholeMinute() {
        #expect(ClockSchedule.nextMinute(after: instant) == Date(timeIntervalSince1970: 1_796_249_160))
        let onTheMinute = Date(timeIntervalSince1970: 1_796_249_160)
        #expect(ClockSchedule.nextMinute(after: onTheMinute) == Date(timeIntervalSince1970: 1_796_249_220))
    }
}

struct ClockZoneCatalogTests {
    private let catalog = ClockZoneCatalog(at: instant)

    private func ids(_ query: String) -> [String] { catalog.search(query).map(\.id) }

    @Test func findsByChinesePinyinEnglishAndOffset() {
        #expect(ids("东京") == ["Asia/Tokyo"])
        #expect(ids("dongjing").contains("Asia/Tokyo"))
        #expect(ids("dong jing").contains("Asia/Tokyo"))
        #expect(ids("tokyo") == ["Asia/Tokyo"])
        #expect(ids("los angeles") == ["America/Los_Angeles"])
        for query in ["gmt+5:45", "utc+5:45", "UTC+5:45"] { #expect(ids(query).contains("Asia/Kathmandu")) }
        // As the list writes it, with a minus sign, and as typed, with a hyphen.
        for query in ["UTC\u{2212}10", "utc-10"] { #expect(ids(query).contains("Pacific/Honolulu")) }
    }

    @Test func returnPicksTheFirstRowShown() {
        #expect(catalog.submitted("") == .system)
        #expect(catalog.submitted("  ") == .system)
        #expect(catalog.submitted("dongjing") == .fixed(zone("Asia/Tokyo")))
        #expect(catalog.submitted("nowhere-at-all") == nil)
    }

    @Test func catalogExpiresAtTheNextDaylightSavingSwitch() throws {
        // Los Angeles springs forward in March; the catalog must expire by then at the latest.
        let laSwitch = try #require(zone("America/Los_Angeles").nextDaylightSavingTimeTransition(after: instant))
        let until = try #require(catalog.validUntil)
        #expect(until <= laSwitch)
        #expect(until > instant)
        #expect(catalog.isValid(at: instant))
        #expect(!catalog.isValid(at: until))
        // Built after the switch, Los Angeles shows its summer offset.
        let later = ClockZoneCatalog(at: laSwitch.addingTimeInterval(60))
        #expect(later.search("los angeles").first?.offset == "UTC\u{2212}7")
    }

    @Test func aliasesDoNotListTheSameCityTwice() {
        let keys = catalog.entries.map { "\($0.city)|\($0.offset)" }
        #expect(Set(keys).count == keys.count)
        #expect(catalog.search("蒂华纳").count == 1)
    }

    @Test func emptyQueryListsEverythingSortedWestToEast() {
        let all = catalog.search("  ")
        #expect(all.count == catalog.entries.count)
        let offsets = all.map { $0.zone.secondsFromGMT(for: instant) }
        #expect(offsets == offsets.sorted())
    }
}

struct DaylightTests {
    private let here = GeoPoint(latitude: 34.05, longitude: -118.24), zone = TimeZone(identifier: "America/Los_Angeles")!

    private func day(_ iso: String, _ place: GeoPoint?) throws -> Daylight {
        Daylight(now: try Date(iso, strategy: .iso8601), zone: zone, place: place)
    }

    @Test func aWinterDayHasANightAtEitherEnd() throws {
        // Los Angeles, December 14: sunrise 06:49, sunset 16:45.
        let day = try day("2026-12-14T22:32:00Z", here), nights = try #require(day.nights)
        #expect(abs(day.hour - 14.533) < 0.01)
        #expect(nights.count == 2 && nights[0].lowerBound == 0 && nights[1].upperBound == 24)
        #expect(abs(nights[0].upperBound - 6.82) < 0.1 && abs(nights[1].lowerBound - 16.75) < 0.1)
        #expect(day.days == [nights[0].upperBound...nights[1].lowerBound])
    }

    @Test func noSunWithoutACityAndNoEndOfDayAtThePole() throws {
        let none = try day("2026-12-14T22:32:00Z", nil)
        #expect(none.nights == nil && none.days == nil)
        let pole = GeoPoint(latitude: 78.2, longitude: -118)
        #expect(try day("2026-12-21T12:00:00Z", pole).nights == [0...24])
        #expect(try day("2026-06-21T12:00:00Z", pole).nights == [])
        #expect(try day("2026-06-21T12:00:00Z", pole).days == [0...24])
    }

    @Test func theHourIsTheClocksOnADaylightSavingSwitch() throws {
        // 12:00 after springing forward on March 14, 2027 is 11 hours from midnight.
        #expect(try day("2027-03-14T19:00:00Z", here).hour == 12)
    }
}
