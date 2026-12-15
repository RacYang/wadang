import Foundation

/// The latest reading of one provider and when it was taken.
nonisolated struct QuotaReading: Equatable, Sendable {
    /// Readings are refreshed every 5 minutes; one this old means several refreshes have failed.
    static let staleAfter: TimeInterval = 15 * 60

    let quota: ProviderQuota
    let readAt: Date

    func isStale(at now: Date) -> Bool { now.timeIntervalSince(readAt) > Self.staleAfter }
}

/// What the quota circle and the menu bar glyph show at a moment, worked out from the readings: the
/// scale in one part per provider shown, each its tightest quota; and for a provider with more than
/// one, the scale it opens into, a part for each of its windows and sub-quotas.
nonisolated struct QuotaBoard: Equatable, Sendable {
    /// One part of the scale.
    struct Segment: Equatable, Sendable {
        /// Under the part's figure.
        let name: String
        /// What the part shows; nil when there is nothing to show (not signed in, not read yet).
        let window: QuotaWindow?
        /// Taken a while ago: drawn gray.
        let stale: Bool
        /// Which window and when it fills, or how old the reading is, for VoiceOver.
        let note: String
    }

    /// The providers shown, in order round the scale.
    let providers: [QuotaProvider]
    /// One per provider shown, in the same order.
    let segments: [Segment]
    /// For each provider with more than one window or sub-quota, its own scale.
    let parts: [QuotaProvider: [Segment]]

    /// Providers whose figure opens into their parts.
    var expandable: Set<QuotaProvider> { Set(parts.keys) }

    init(readings: [QuotaProvider: QuotaReading], now: Date, providers: [QuotaProvider] = QuotaProvider.allCases) {
        self.providers = providers
        var segments: [Segment] = []
        var parts: [QuotaProvider: [Segment]] = [:]
        for provider in providers {
            guard let reading = readings[provider], !reading.quota.isEmpty,
                  let tightest = reading.quota.tightestWithPart(at: now) else {
                segments.append(Segment(name: provider.name, window: nil, stale: false, note: ""))
                continue
            }
            let quota = reading.quota, stale = reading.isStale(at: now)
            let age = now.timeIntervalSince(reading.readAt)
            func segment(_ name: String, _ window: QuotaWindow) -> Segment {
                Segment(name: name, window: window, stale: stale, note: Self.note(window, stale: stale, age: age, now: now))
            }
            var main = segment(provider.name, tightest.window)
            if let part = tightest.part {
                main = Segment(name: main.name, window: main.window, stale: stale, note: "\(part) \(main.note)")
            }
            segments.append(main)
            // Its own windows by how long they run, then each sub-quota by name. With a quota of
            // its own, a sub-quota is named with its window ("每周 Fable"); without (Antigravity's
            // models), by its name alone.
            let own = (quota.own?.windows ?? []).map { segment(QuotaText.windowName($0.length), $0.current(at: now)) }
            let subs = quota.parts.compactMap { pool in
                pool.shown(at: now).map { segment(quota.own == nil ? pool.name : "\(QuotaText.windowName($0.length)) \(pool.name)", $0) }
            }
            if own.count + subs.count > 1 { parts[provider] = own + subs }
        }
        self.segments = segments
        self.parts = parts
    }

    /// The one part that stands for all where there is room for one: what most needs watching among
    /// the readings that still hold, an old one only when there is no other. Nil when none has one.
    static func tightest(_ segments: [Segment], at now: Date) -> Segment? {
        let read = segments.filter { $0.window != nil }, fresh = read.filter { !$0.stale }
        let order = QuotaWindow.needsWatching(at: now)
        return (fresh.isEmpty ? read : fresh).min { order($0.window!.current(at: now), $1.window!.current(at: now)) }
    }

    /// A part's note; an old reading says how old in place of the reset.
    static func note(_ window: QuotaWindow, stale: Bool, age: TimeInterval, now: Date) -> String {
        guard stale else { return QuotaText.note(window, now: now) }
        return "\(QuotaText.windowName(window.length)) · \(QuotaText.readAge(age))"
    }
}
