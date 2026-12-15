import Foundation

/// Which time zone the clock shows: the system's, or one the user picked. Saved in user defaults
/// as the zone identifier; no value means follow the system.
nonisolated enum ClockZone: Equatable, Sendable {
    case system
    case fixed(TimeZone)

    static let defaultsKey = "clockTimeZone"

    /// The saved choice. A missing or unknown identifier (one a system update dropped) means follow
    /// the system, so the clock never shows a zone the user can no longer see in the list.
    static func load(from defaults: UserDefaults) -> ClockZone {
        guard let id = defaults.string(forKey: defaultsKey), let zone = TimeZone(identifier: id) else {
            return .system
        }
        return .fixed(zone)
    }

    func save(to defaults: UserDefaults) {
        switch self {
        case .system: defaults.removeObject(forKey: Self.defaultsKey)
        case .fixed(let zone): defaults.set(zone.identifier, forKey: Self.defaultsKey)
        }
    }

    /// The zone to draw with. `system` is read at call time, so a system time-zone change shows up
    /// at the next redraw.
    func resolved(system: TimeZone = .autoupdatingCurrent) -> TimeZone {
        switch self {
        case .system: system
        case .fixed(let zone): zone
        }
    }
}

/// Formatting and lookup for the clock. Free of view code so it can be tested. Names are in
/// Simplified Chinese to match the rest of the app.
nonisolated enum ClockText {
    static let locale = Locale(identifier: "zh_Hans")

    /// "14:32": 24-hour, hours zero-padded so the width never changes.
    static func time(_ date: Date, in zone: TimeZone) -> String {
        let parts = calendar(zone).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// City name ("东京", "洛杉矶"). Zones without a city (`Etc/GMT+5`, `GMT`) fall back to the
    /// offset.
    static func city(_ zone: TimeZone, at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = zone
        formatter.dateFormat = "VVV"
        let name = formatter.string(from: date)
        // ICU answers "未知地点" (unknown location) when the zone has no exemplar city.
        if name.isEmpty || name == "未知地点" || zone.identifier.hasPrefix("Etc/") { return offset(zone, at: date) }
        return name
    }

    /// "GMT+9", "GMT-3:30", "GMT" — the offset at `date`, so it follows daylight saving.
    static func offset(_ zone: TimeZone, at date: Date = Date()) -> String {
        let seconds = zone.secondsFromGMT(for: date)
        guard seconds != 0 else { return "GMT" }
        let sign = seconds < 0 ? "-" : "+"
        let minutes = abs(seconds) / 60
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "GMT\(sign)\(h)" : "GMT\(sign)\(h):\(String(format: "%02d", m))"
    }

    /// "UTC+9", "UTC−3:30", "UTC" — the same offset as the zone list writes it.
    static func utcOffset(_ zone: TimeZone, at date: Date = Date()) -> String {
        offset(zone, at: date).replacingOccurrences(of: "GMT", with: "UTC").replacingOccurrences(of: "-", with: "\u{2212}")
    }

    /// How far `zone` is ahead of `reference` at `date`, in minutes; negative when behind.
    static func minutesAhead(_ zone: TimeZone, of reference: TimeZone, at date: Date) -> Int {
        (zone.secondsFromGMT(for: date) - reference.secondsFromGMT(for: date)) / 60
    }

    /// Spoken label for the menu bar item, e.g. "东京 14:32".
    static func accessibility(_ date: Date, zone: ClockZone) -> String {
        let resolved = zone.resolved()
        switch zone {
        case .system: return time(date, in: resolved)
        case .fixed: return "\(city(resolved, at: date)) \(time(date, in: resolved))"
        }
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

/// When to redraw: on the next whole minute, so the menu bar flips exactly when the minute changes.
nonisolated enum ClockSchedule {
    static func nextMinute(after date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 60).rounded(.down) * 60 + 60)
    }
}

/// Every zone the user can pick, searchable by Chinese city name, its pinyin, the English
/// identifier or the offset.
nonisolated struct ClockZoneCatalog: Sendable {
    struct Entry: Equatable, Sendable, Identifiable {
        let zone: TimeZone
        let city: String
        let offset: String
        let keys: [String]
        var id: String { zone.identifier }
    }

    let entries: [Entry]
    /// The next daylight saving switch in any listed zone: from then on some offsets (and the order)
    /// are wrong and the catalog has to be built again. `nil` when no zone switches any more.
    let validUntil: Date?

    init(identifiers: [String] = TimeZone.knownTimeZoneIdentifiers, at date: Date = Date()) {
        let zones = identifiers.compactMap { TimeZone(identifier: $0) }
        validUntil = zones.compactMap { $0.nextDaylightSavingTimeTransition(after: date) }.min()
        // The system list keeps old aliases (America/Ensenada beside America/Tijuana) that show up
        // as the same city twice; keep the first of each city and offset.
        var seen = Set<String>()
        entries = zones
            .map { zone in
                let city = ClockText.city(zone, at: date)
                let offset = ClockText.offset(zone, at: date)
                let pinyin = Self.normalize(city.applyingTransform(.toLatin, reverse: false) ?? "")
                let english = Self.normalize(zone.identifier.replacingOccurrences(of: "_", with: " "))
                return Entry(zone: zone, city: city, offset: ClockText.utcOffset(zone, at: date),
                             keys: [Self.normalize(city), pinyin, pinyin.replacingOccurrences(of: " ", with: ""),
                                    english, Self.normalize(offset), Self.normalize(offset).replacingOccurrences(of: "gmt", with: "utc")])
            }
            .filter { seen.insert("\($0.city)|\($0.offset)").inserted }
            .sorted {
                let a = $0.zone.secondsFromGMT(for: date), b = $1.zone.secondsFromGMT(for: date)
                return a != b ? a < b : $0.city.localizedStandardCompare($1.city) == .orderedAscending
            }
    }

    /// Entries whose any key contains every word of `query`. An empty query returns everything.
    func search(_ query: String) -> [Entry] {
        let words = Self.normalize(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return entries }
        return entries.filter { entry in
            words.allSatisfy { word in entry.keys.contains { $0.contains(word) } }
        }
    }

    /// Whether the offsets and order still hold at `date`.
    func isValid(at date: Date) -> Bool {
        validUntil.map { date < $0 } ?? true
    }

    /// What Return picks: the first row shown, which is "跟随系统" while the search is empty.
    func submitted(_ query: String) -> ClockZone? {
        if Self.normalize(query).trimmingCharacters(in: .whitespaces).isEmpty { return .system }
        return search(query).first.map { .fixed($0.zone) }
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2212}", with: "-")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "/", with: " ")
            .lowercased()
    }
}
