import Foundation

/// Where the moon is in the sky and how much of it is lit.
nonisolated enum Moon {
    /// The altitude at which the moon's upper edge touches the horizon, seen from the ground with
    /// refraction: moonrise and moonset.
    static let horizon = -0.833

    /// What the moon looks like at a moment: how high it stands, how much of its face is lit, and
    /// whether it is waxing (lit on the side away from the setting sun's path, the right as seen
    /// from the northern hemisphere).
    struct Look: Equatable {
        var altitude: Double
        var illumination: Double
        var waxing: Bool
    }

    /// The moon's place on the ecliptic, from the Astronomical Almanac's low-precision formulae
    /// (a few tenths of a degree): longitude, latitude and horizontal parallax, in degrees.
    private static func ecliptic(_ n: Double) -> (longitude: Double, latitude: Double, parallax: Double) {
        let t = n / 36525
        func s(_ a: Double, _ b: Double) -> Double { sin((a + b * t) * .pi / 180) }
        func c(_ a: Double, _ b: Double) -> Double { cos((a + b * t) * .pi / 180) }
        let longitude = 218.32 + 481267.881 * t
            + 6.29 * s(135.0, 477198.87) - 1.27 * s(259.3, -413335.36) + 0.66 * s(235.7, 890534.22)
            + 0.21 * s(269.9, 954397.74) - 0.19 * s(357.5, 35999.05) - 0.11 * s(186.5, 966404.03)
        let latitude = 5.13 * s(93.3, 483202.02) + 0.28 * s(228.2, 960400.89)
            - 0.28 * s(318.3, 6003.15) - 0.17 * s(217.6, -407332.21)
        let parallax = 0.9508 + 0.0518 * c(135.0, 477198.87) + 0.0095 * c(259.3, -413335.36)
            + 0.0078 * c(235.7, 890534.22) + 0.0028 * c(269.9, 954397.74)
        return (longitude, latitude, parallax)
    }

    /// Altitude of the moon's centre as seen from `place` (parallax included, refraction not).
    static func altitude(at date: Date, at place: GeoPoint) -> Double {
        let n = Sky.days(date), rad = Double.pi / 180
        let (longitude, latitude, parallax) = ecliptic(n)
        let lambda = longitude * rad, beta = latitude * rad, epsilon = Sky.obliquity(n)
        let rightAscension = atan2(sin(lambda) * cos(epsilon) - tan(beta) * sin(epsilon), cos(lambda))
        let declination = asin(sin(beta) * cos(epsilon) + cos(beta) * sin(epsilon) * sin(lambda))
        let geocentric = Sky.altitude(rightAscension: rightAscension, declination: declination, days: n, at: place)
        return geocentric - parallax * cos(geocentric * rad)
    }

    /// How high the moon is at `date` over `place` and how much of it is lit.
    static func look(at date: Date, at place: GeoPoint) -> Look {
        let n = Sky.days(date), rad = Double.pi / 180
        let (longitude, latitude, _) = ecliptic(n)
        var apart = (longitude - Sky.sunLongitude(n)).truncatingRemainder(dividingBy: 360)
        if apart < 0 { apart += 360 }
        let elongation = acos(cos(latitude * rad) * cos(apart * rad))
        return Look(altitude: altitude(at: date, at: place), illumination: (1 - cos(elongation)) / 2, waxing: apart < 180)
    }
}

/// What the sun and the moon share: time since J2000, the tilt of the earth's axis, the sun's
/// place on the ecliptic, and turning a place in the sky into an altitude over a place on earth.
nonisolated enum Sky {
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
