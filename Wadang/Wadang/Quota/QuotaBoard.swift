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

/// What the quota card and the menu bar glyph show at a moment, worked out from the readings:
/// the window that leads the card, one line per quota (a provider's parts indented under its
/// name), and the dots of the glyph.
nonisolated struct QuotaBoard: Equatable, Sendable {
    struct Hero: Equatable, Sendable {
        let provider: QuotaProvider
        /// The part's name, or nil for the provider's own quota.
        let part: String?
        let window: QuotaWindow
        /// How old its reading is, when it is stale.
        var staleFor: TimeInterval? = nil
    }

    struct Line: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// A provider with no quota of its own: its name over its parts.
            case heading
            /// A provider's own quota.
            case main
            /// A part of a provider's quota, indented under its name.
            case sub
            /// Parts folded away when the card is full, said in one short line under the provider's
            /// own quota: "Fable、Opus 已满".
            case folded
        }

        let kind: Kind
        let provider: QuotaProvider
        let name: String
        /// Nil for a heading and a folded line.
        let window: QuotaWindow?
        var note: String
        /// Taken a while ago: drawn dim, and the note says how long.
        let stale: Bool

        var height: CGFloat {
            switch kind {
            case .heading, .folded: 22
            case .main: 36
            case .sub: 34
            }
        }
    }

    /// Where the lines start under the big figure, and how much of the card they may fill.
    static let linesTop: CGFloat = 82
    static let linesSpace: CGFloat = 298 - 82 - 12

    let hero: Hero?
    let lines: [Line]
    /// One row per provider shown, in card order: how many of its 5 dots are lit.
    let glyph: [Int]

    init(readings: [QuotaProvider: QuotaReading], now: Date, space: CGFloat = Self.linesSpace) {
        var lines: [Line] = []
        var candidates: [Hero] = []
        var glyph: [Int] = []
        for provider in QuotaProvider.allCases {
            guard let reading = readings[provider], !reading.quota.isEmpty else { continue }
            let quota = reading.quota, stale = reading.isStale(at: now)
            let age = now.timeIntervalSince(reading.readAt), staleFor = stale ? age : nil
            func line(_ kind: Line.Kind, _ name: String, _ window: QuotaWindow?) -> Line {
                Line(kind: kind, provider: provider, name: name, window: window,
                     note: window.map { Self.note($0, stale: stale, age: age, now: now) } ?? "", stale: stale)
            }
            if let own = quota.own, let window = own.shown(at: now) {
                lines.append(line(.main, provider.name, window))
                candidates.append(Hero(provider: provider, part: nil, window: window, staleFor: staleFor))
            } else {
                lines.append(line(.heading, provider.name, nil))
            }
            for part in quota.parts {
                guard let window = part.shown(at: now) else { continue }
                lines.append(line(.sub, part.name, window))
                candidates.append(Hero(provider: provider, part: part.name, window: window, staleFor: staleFor))
            }
            if let tightest = quota.tightest(at: now) {
                glyph.append(Self.litDots(tightest.remaining))
            }
        }
        let order = QuotaWindow.needsWatching(at: now)
        hero = candidates.min { order($0.window, $1.window) }
        self.lines = Self.fold(lines, into: space, now: now)
        self.glyph = glyph
    }

    static func note(_ window: QuotaWindow, stale: Bool, age: TimeInterval, now: Date) -> String {
        guard stale else { return QuotaText.note(window, now: now) }
        let which = window.isFull ? "已满" : QuotaText.windowName(window.length)
        return "\(which) · \(QuotaText.readAge(age))"
    }

    /// Lit dots out of 5 for a share left: none only when nothing is left.
    static func litDots(_ remaining: Double) -> Int {
        remaining < 0.005 ? 0 : min(5, max(1, Int((remaining * 5).rounded())))
    }

    /// When the lines do not fit, full parts go first: their rows go, and the provider says they are
    /// full on its name line when it has no quota of its own, else in a short line under it. If
    /// that is still too tall, the parts that least need watching go next, counted the same way.
    static func fold(_ lines: [Line], into space: CGFloat, now: Date) -> [Line] {
        var lines = lines
        func total() -> CGFloat { lines.reduce(0) { $0 + $1.height } }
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
                guard let top = lines.firstIndex(where: { $0.provider == provider && $0.kind != .sub }) else { continue }
                let (names, note) = said(provider)
                if lines[top].kind == .heading {
                    lines[top].note = [names, note].filter { !$0.isEmpty }.joined(separator: " ")
                } else {
                    let end = lines[(top + 1)...].firstIndex { $0.kind != .sub } ?? lines.endIndex
                    lines.insert(Line(kind: .folded, provider: provider, name: names, window: nil, note: note,
                                      stale: lines[top].stale), at: end)
                }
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
