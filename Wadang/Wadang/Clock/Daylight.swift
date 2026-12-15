import Foundation

/// The shown city's day on the 24-hour scale: its hour now, and when the sun is down.
nonisolated struct Daylight: Equatable, Sendable {
    /// The time now in hours from midnight, by the city's clock.
    let hour: Double
    /// Stretches with the sun below the horizon, in hours; empty in a polar summer. Nil for a zone
    /// with no city, which has no sun.
    let nights: [ClosedRange<Double>]?

    init(now: Date, zone: TimeZone, place: GeoPoint?) {
        let hour = Self.hour(now, in: zone)
        self.hour = hour
        nights = place.map { place in
            // The whole day is laid out on the clock's present offset, so noon stays at the top on
            // the day the clocks change too.
            let midnight = now.addingTimeInterval(-hour * 3600)
            func height(_ h: Double) -> Double { Sun.altitude(at: midnight.addingTimeInterval(h * 3600), at: place) - Sun.horizon }
            let step = 0.1
            var nights: [ClosedRange<Double>] = []
            var last = height(0), from: Double? = last < 0 ? 0 : nil
            for i in 1...240 {
                let h = Double(i) * step, next = height(h)
                if (last < 0) != (next < 0) {
                    let crossing = h - step + step * last / (last - next)
                    if let start = from {
                        nights.append(start...crossing)
                        from = nil
                    } else {
                        from = crossing
                    }
                }
                last = next
            }
            if let from { nights.append(from...24) }
            return nights
        }
    }

    /// Stretches with the sun up; nil without a sun.
    var days: [ClosedRange<Double>]? {
        nights.map { nights in
            var days: [ClosedRange<Double>] = [], from = 0.0
            for night in nights {
                if night.lowerBound > from { days.append(from...night.lowerBound) }
                from = night.upperBound
            }
            if from < 24 { days.append(from...24) }
            return days
        }
    }

    static func hour(_ date: Date, in zone: TimeZone) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
    }
}
