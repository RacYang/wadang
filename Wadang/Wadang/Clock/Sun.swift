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

    /// Whether it is day in `zone`: by the sun over its city, or, for a zone without one, by the clock.
    static func isUp(at date: Date, in zone: TimeZone) -> Bool {
        if let place = ZoneLocations.location(of: zone) { return altitude(at: date, at: place) >= horizon }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return (6..<18).contains(calendar.component(.hour, from: date))
    }
}

/// Time since J2000, the tilt of the earth's axis, the sun's place on the ecliptic, and turning a
/// place in the sky into an altitude over a place on earth.
nonisolated private enum Sky {
    /// Days since J2000.0.
    static func days(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
    }

    /// The obliquity of the ecliptic, in radians.
    static func obliquity(_ n: Double) -> Double {
        (23.439 - 0.0000004 * n) * .pi / 180
    }

    /// The sun's ecliptic longitude in degrees, from NOAA's low-precision solar formulae.
    static func sunLongitude(_ n: Double) -> Double {
        let meanLongitude = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = (357.528 + 0.9856003 * n).truncatingRemainder(dividingBy: 360) * .pi / 180
        return meanLongitude + 1.915 * sin(meanAnomaly) + 0.020 * sin(2 * meanAnomaly)
    }

    /// Geocentric altitude in degrees of a body at the given right ascension and declination
    /// (radians), `n` days after J2000, over `place`.
    static func altitude(rightAscension: Double, declination: Double, days n: Double, at place: GeoPoint) -> Double {
        let rad = Double.pi / 180
        let siderealHours = (18.697374558 + 24.06570982441908 * n).truncatingRemainder(dividingBy: 24)
        let hourAngle = (siderealHours * 15 + place.longitude) * rad - rightAscension
        let lat = place.latitude * rad
        return asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)) / rad
    }
}
