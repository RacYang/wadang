import CoreGraphics
import Foundation

/// The latest reading of one provider and when it was taken.
nonisolated struct QuotaReading: Equatable, Sendable {
    /// Readings are refreshed every 5 minutes; one this old means several refreshes have failed.
    static let staleAfter: TimeInterval = 15 * 60

    let quota: ProviderQuota
    let readAt: Date

    func isStale(at now: Date) -> Bool { now.timeIntervalSince(readAt) > Self.staleAfter }
}

/// What the quota card and the menu bar glyph show at a moment, worked out from the readings: one
/// line per provider, its tightest quota, as the glyph's bar shows it; and for the provider opened,
/// its own quota (else still its tightest part) with its parts under it.
nonisolated struct QuotaBoard: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// A provider's line.
            case main
            /// A part of the opened provider's quota, under its line.
            case sub
            /// Parts folded away when the card is full, said in one short line under the provider's
            /// parts: "Fable、Opus 已满".
            case folded
        }

        let kind: Kind
        let provider: QuotaProvider
        let name: String
        /// On a provider's line that shows one of its parts, that part's name.
        var tag: String? = nil
        /// Nil for a folded line.
        let window: QuotaWindow?
        var note: String
        /// Taken a while ago: drawn dim, and the note says how long.
        let stale: Bool
        /// The last line of its provider's: the space after it parts it from the next provider.
        var endsGroup = true

        /// The line's own height: name, dots, note.
        var block: CGFloat {
            switch kind {
            case .main: QuotaBoard.mainBlock
            case .sub: 44
            case .folded: 14
            }
        }
        /// With the space after it.
        var height: CGFloat { block + (endsGroup ? QuotaBoard.groupGap : kind == .main ? 12 : 10) }
    }

    /// Where the lines start, the margin under them, and how much of the card they may fill.
    static let linesTop: CGFloat = 20
    static let linesBottom: CGFloat = 4
    static let groupGap: CGFloat = 16
    static let mainBlock: CGFloat = 51
    static let tallest: CGFloat = 340
    static let linesSpace: CGFloat = tallest - linesTop - linesBottom
    /// Before the first reading, or with none signed in, the card keeps a blank row for each.
    static let placeholderHeight = linesTop + CGFloat(QuotaProvider.allCases.count) * (mainBlock + groupGap) + linesBottom

    let lines: [Line]
    /// One place per provider, in card order: the share left of its tightest window, nil for one
    /// with nothing to show.
    let glyph: [Double?]
    /// Providers with parts to show, which open when their line is clicked.
    let expandable: Set<QuotaProvider>
    /// The one whose parts are shown.
    let expanded: QuotaProvider?

    /// The card is as tall as its lines, up to the tallest card.
    var cardHeight: CGFloat {
        guard !lines.isEmpty else { return Self.placeholderHeight }
        return Self.linesTop + lines.reduce(0) { $0 + $1.height } + Self.linesBottom
    }

    init(readings: [QuotaProvider: QuotaReading], now: Date, expanded: QuotaProvider? = nil,
         space: CGFloat = Self.linesSpace) {
        var lines: [Line] = []
        var glyph: [Double?] = []
        var expandable: Set<QuotaProvider> = []
        for provider in QuotaProvider.allCases {
            guard let reading = readings[provider], !reading.quota.isEmpty,
                  let tightest = reading.quota.tightestWithPart(at: now) else {
                glyph.append(nil)
                continue
            }
            let quota = reading.quota, stale = reading.isStale(at: now)
            let age = now.timeIntervalSince(reading.readAt)
            func line(_ kind: Line.Kind, _ name: String, _ window: QuotaWindow?, tag: String? = nil) -> Line {
                Line(kind: kind, provider: provider, name: name, tag: tag, window: window,
                     note: window.map { Self.note($0, stale: stale, age: age, now: now) } ?? "", stale: stale)
            }
            glyph.append(tightest.window.remaining)
            let parts = quota.parts.compactMap { part in part.shown(at: now).map { (part.name, $0) } }
            if !parts.isEmpty { expandable.insert(provider) }
            guard provider == expanded, !parts.isEmpty else {
                lines.append(line(.main, provider.name, tightest.window, tag: tightest.part))
                continue
            }
            if let own = quota.own, let window = own.shown(at: now) {
                lines.append(line(.main, provider.name, window))
            } else {
                lines.append(line(.main, provider.name, tightest.window, tag: tightest.part))
            }
            for (name, window) in parts {
                lines.append(line(.sub, name, window))
            }
        }
        self.lines = Self.spaced(Self.fold(lines, into: space, now: now))
        self.glyph = glyph
        self.expandable = expandable
        self.expanded = expanded.flatMap { expandable.contains($0) ? $0 : nil }
    }

    /// The note of a row; an old reading says how old in place of the reset.
    static func note(_ window: QuotaWindow, stale: Bool, age: TimeInterval, now: Date) -> String {
        guard stale else { return QuotaText.note(window, now: now) }
        return "\(QuotaText.windowName(window.length)) · \(QuotaText.readAge(age))"
    }

    /// Marks the last line of each provider's.
    static func spaced(_ lines: [Line]) -> [Line] {
        var lines = lines
        for i in lines.indices { lines[i].endsGroup = i + 1 == lines.count || lines[i + 1].provider != lines[i].provider }
        return lines
    }

    /// How many of `count` dots are lit for `remaining`: anything left lights at least one.
    static func litDots(_ remaining: Double, of count: Int) -> Int {
        remaining < 0.005 ? 0 : min(count, max(1, Int((remaining * Double(count)).rounded())))
    }

    /// The provider whose line is at `y` in the card.
    func provider(atY y: CGFloat) -> QuotaProvider? {
        var top = Self.linesTop
        for line in lines {
            if y >= top && y < top + line.height { return line.provider }
            top += line.height
        }
        return nil
    }

    /// When the lines do not fit, full parts go first: their rows go, and a short line under the
    /// provider's parts says they are full. If that is still too tall, the parts that least need
    /// watching go next, counted the same way.
    static func fold(_ lines: [Line], into space: CGFloat, now: Date) -> [Line] {
        var lines = lines
        func total() -> CGFloat { spaced(lines).reduce(0) { $0 + $1.height } }
        guard total() > space else { return lines }
        var full: [QuotaProvider: [String]] = [:]
        var hidden: [QuotaProvider: Int] = [:]
        /// The names of the full parts, and what is said of them and of the parts left out.
        func said(_ provider: QuotaProvider) -> (names: String, note: String) {
            let names = full[provider]?.joined(separator: "、") ?? ""
            let note = [names.isEmpty ? nil : "已满", hidden[provider].map { "另 \($0) 项" }].compactMap { $0 }
            return (names, note.joined(separator: " · "))
        }
        /// Puts what was folded where it is said, adding the short line where there is none yet.
        func settle() {
            lines.removeAll { $0.kind == .folded }
            for provider in QuotaProvider.allCases where full[provider] != nil || hidden[provider] != nil {
                guard let top = lines.firstIndex(where: { $0.provider == provider && $0.kind == .main }) else { continue }
                let (names, note) = said(provider)
                let end = lines[(top + 1)...].firstIndex { $0.kind != .sub } ?? lines.endIndex
                lines.insert(Line(kind: .folded, provider: provider, name: names, window: nil, note: note,
                                  stale: lines[top].stale), at: end)
            }
        }
        lines.removeAll { line in
            guard line.kind == .sub, line.window?.isFull == true else { return false }
            full[line.provider, default: []].append(line.name)
            return true
        }
        settle()
        let order = QuotaWindow.needsWatching(at: now)
        while total() > space,
              let i = lines.indices.filter({ lines[$0].kind == .sub && lines[$0].window != nil })
                  .max(by: { order(lines[$0].window ?? .init(length: 1, remaining: 1, resetsAt: nil),
                                   lines[$1].window ?? .init(length: 1, remaining: 1, resetsAt: nil)) }) {
            hidden[lines[i].provider, default: 0] += 1
            lines.remove(at: i)
            settle()
        }
        return lines
    }
}
