import Foundation

/// A place on Earth, in degrees: latitude north positive, longitude east positive.
nonisolated struct GeoPoint: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
}

/// Where each time zone's principal city is, from the system's tz database: `zone.tab` gives the
/// coordinates of every canonical zone, `tzdata.zi` maps older names (Asia/Calcutta, Europe/Kiev)
/// to them. Zones without a city (GMT, Etc/…) have no location.
nonisolated enum ZoneLocations {
    static let directory = "/usr/share/zoneinfo"

    /// Read once, on first use.
    static let system: [String: GeoPoint] = {
        func read(_ name: String) -> String { (try? String(contentsOfFile: "\(directory)/\(name)", encoding: .utf8)) ?? "" }
        return table(zoneTab: read("zone.tab"), links: read("tzdata.zi"))
    }()

    static func location(of zone: TimeZone, in table: [String: GeoPoint] = system) -> GeoPoint? {
        table[zone.identifier]
    }

    /// Canonical zones from `zone.tab` (`CC<TAB>±DDMM±DDDMM<TAB>Zone/Name…`), plus every alias whose
    /// link line in `tzdata.zi` (`L Target Alias`) points at one of them.
    static func table(zoneTab: String, links: String) -> [String: GeoPoint] {
        var out: [String: GeoPoint] = [:]
        for line in zoneTab.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            if fields.count >= 3, let point = coordinates(String(fields[1])) { out[String(fields[2])] = point }
        }
        for line in links.split(separator: "\n") where line.hasPrefix("L ") {
            let fields = line.split(separator: " ")
            if fields.count == 3, out[String(fields[2])] == nil, let point = out[String(fields[1])] {
                out[String(fields[2])] = point
            }
        }
        return out
    }

    /// ISO 6709 as `zone.tab` writes it: `±DDMM[SS]±DDDMM[SS]`.
    static func coordinates(_ text: String) -> GeoPoint? {
        let chars = Array(text)
        guard chars.first == "+" || chars.first == "-",
              let split = chars.indices.dropFirst().first(where: { chars[$0] == "+" || chars[$0] == "-" }),
              let lat = degrees(chars[..<split], width: 2), let lon = degrees(chars[split...], width: 3)
        else { return nil }
        return GeoPoint(latitude: lat, longitude: lon)
    }

    private static func degrees(_ part: ArraySlice<Character>, width: Int) -> Double? {
        let digits = Array(part.dropFirst())
        guard digits.count == width + 2 || digits.count == width + 4, digits.allSatisfy(\.isNumber) else { return nil }
        func number(_ r: Range<Int>) -> Double { r.upperBound <= digits.count ? Double(String(digits[r]))! : 0 }
        let value = number(0..<width) + number(width..<width + 2) / 60 + number(width + 2..<width + 4) / 3600
        return part.first == "-" ? -value : value
    }
}

/// Where the sun is in the sky.
nonisolated enum Sun {
    /// The altitude at which the sun's upper edge touches the horizon, with refraction: sunrise
    /// and sunset.
    static let horizon = -0.833

    /// Altitude of the sun's centre above the horizon in degrees, from NOAA's low-precision solar
    /// formulae (within a few hundredths of a degree for this century; refraction not included).
    static func altitude(at date: Date, at place: GeoPoint) -> Double {
        let n = Sky.days(date)
        let lambda = Sky.sunLongitude(n) * .pi / 180, epsilon = Sky.obliquity(n)
        let rightAscension = atan2(cos(epsilon) * sin(lambda), cos(lambda))
        let declination = asin(sin(epsilon) * sin(lambda))
        return Sky.altitude(rightAscension: rightAscension, declination: declination, days: n, at: place)
    }

    /// The local day holding `now` in `zone`, midnight to midnight: 23 or 25 hours on the days the
    /// clocks change.
    static func day(of now: Date, in zone: TimeZone) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.dateInterval(of: .day, for: now)!
    }

    /// The sun's altitude every `step` seconds across `day`, both ends included.
    static func path(over day: DateInterval, at place: GeoPoint,
                     step: TimeInterval = 300) -> [(date: Date, altitude: Double)] {
        stride(from: 0, through: day.duration, by: step).map { offset in
            let date = day.start.addingTimeInterval(offset)
            return (date, altitude(at: date, at: place))
        }
    }
}
