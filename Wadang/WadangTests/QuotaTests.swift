import Foundation
import Testing
@testable import Wadang

/// Answers as this Mac's tools and the usage endpoint gave them on 2026-12-09, with account
/// identifiers and grant ids taken out.
enum QuotaSamples {
    static let antigravity = #"""
    {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t9%\t2026-12-13T01:02:58Z\n","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},"command":{"name":"usage","data":{"description":"Within each group, models share a weekly limit and a 5-hour limit.","groups":[{"name":"Gemini Models","description":"Models within this group: Gemini 4 Neon","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.09181814640760422,"reset_time":"2026-12-13T01:02:58Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.9403465390205383,"reset_time":"2026-12-09T11:00:37Z"}]},{"name":"Claude and GPT models","description":"Models within this group: Claude Opus 5.5","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}
    """#

    static let codex = #"""
    {"id":1,"result":{"userAgent":"wadang/0.174.0 (Mac OS 27.2.1; arm64) unknown (wadang; 1.0)","codexHome":"/Users/me/.codex","platformFamily":"unix","platformOs":"macos"}}
    {"method":"remoteControl/status/changed","params":{"status":"disabled"},"emittedAtMs":1796805783252}
    {"id":2,"result":{"ordinaryUsageAllowed":true,"rateLimits":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":13,"windowDurationMins":10080,"resetsAt":1796889859},"secondary":null,"credits":{"hasCredits":true,"unlimited":false,"balance":"44769.5716545000"},"individualLimit":null,"spendControlReached":false,"planType":"prolite","rateLimitReachedType":null},"rateLimitsByLimitId":{"codex":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":13,"windowDurationMins":10080,"resetsAt":1796889859},"secondary":null,"credits":null,"individualLimit":null,"spendControlReached":false,"planType":"prolite","rateLimitReachedType":null}},"rateLimitResetCredits":{"availableCount":2,"credits":[]},"rateLimitUpsell":null}}
    {"method":"account/updated","params":{"authMode":"chatgpt","planType":"prolite","reason":"workspaceRoutingReady"},"emittedAtMs":1796805784499}
    """#

    static let claude = #"""
    {"five_hour":{"utilization":2.0,"utilization_precise":1.7,"resets_at":"2026-12-09T11:49:59.948529+00:00","limit_dollars":null,"locked_reason":null},"seven_day":{"utilization":12.0,"utilization_precise":11.5,"resets_at":"2026-12-13T16:59:59.948550+00:00"},"seven_day_opus":null,"tangelo":null,"extra_usage":{"is_enabled":false,"monthly_limit":null},"limits":[{"kind":"session","group":"session","percent":2,"severity":"normal","resets_at":"2026-12-09T11:49:59.948529+00:00","scope":null,"is_active":false,"percent_precise":1.7},{"kind":"weekly_all","group":"weekly","percent":12,"severity":"normal","resets_at":"2026-12-13T16:59:59.948550+00:00","scope":null,"is_active":true,"percent_precise":11.5},{"kind":"weekly_scoped","group":"weekly","percent":0,"severity":"normal","resets_at":"2026-12-13T17:00:00+00:00","scope":{"model":{"id":null,"display_name":"Fable"},"surface":null},"is_active":false,"percent_precise":0.0}],"spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2}}}
    """#
}

private func date(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }
private let h5 = QuotaWindow.fiveHours, week = QuotaWindow.week

struct QuotaParsingTests {
    @Test func antigravityGroupsBecomePartsWithBothWindows() throws {
        guard case .quota(let quota) = QuotaParsing.antigravity(Data(QuotaSamples.antigravity.utf8)) else {
            Issue.record("not read"); return
        }
        #expect(quota.provider == .antigravity)
        #expect(quota.own == nil)
        #expect(quota.parts.map(\.name) == ["Gemini", "Claude 与 GPT"])
        let gemini = quota.parts[0].windows
        #expect(gemini.map(\.length) == [week, h5])
        #expect(abs(gemini[0].remaining - 0.0918) < 0.001)
        #expect(gemini[0].resetsAt == date("2026-12-13T01:02:58Z"))
        // A whole 1 is a number, not a JSON true.
        let other = quota.parts[1].windows
        #expect(other.map(\.remaining) == [1, 1])
        #expect(other.allSatisfy { $0.resetsAt == nil })
    }

    @Test func antigravityThatRanAPromptIsNotAskedAgain() {
        let prompt = #"{"conversation_id":"abc","status":"SUCCESS","response":"Usage is …","num_turns":1}"#
        #expect(QuotaParsing.antigravity(Data(prompt.utf8)) == .notUsage)
        let failed = #"{"status":"ERROR","command":{"name":"usage"}}"#
        #expect(QuotaParsing.antigravity(Data(failed.utf8)) == .unreadable)
        // An error without the command (offline, signed out) is asked again next time.
        let offline = #"{"status":"ERROR","error":"network unreachable"}"#
        #expect(QuotaParsing.antigravity(Data(offline.utf8)) == .unreadable)
        #expect(QuotaParsing.antigravity(Data("not json".utf8)) == .unreadable)
    }

    @Test func aNoticeAroundTheJSONIsSkipped() {
        let noisy = "A new version is available.\n" + QuotaSamples.antigravity + "\n"
        guard case .quota = QuotaParsing.antigravity(Data(noisy.utf8)) else { Issue.record("not read"); return }
    }

    @Test func groupNamesReadNaturally() {
        #expect(QuotaParsing.groupName("Gemini Models") == "Gemini")
        #expect(QuotaParsing.groupName("Claude and GPT models") == "Claude 与 GPT")
        #expect(QuotaParsing.groupName("Models") == "Models")
        #expect(QuotaParsing.groupName("Image") == "Image")
    }

    @Test func codexAnswerIsFoundAmongNotifications() throws {
        let response = try #require(QuotaParsing.codexResponse(Data(QuotaSamples.codex.utf8), id: 2))
        guard case .quota(let quota) = QuotaParsing.codex(response) else { Issue.record("not read"); return }
        #expect(quota.provider == .codex)
        #expect(quota.parts.isEmpty)
        let window = try #require(quota.own?.windows.first)
        #expect(quota.own?.windows.count == 1)
        #expect(window.length == week)
        #expect(abs(window.remaining - 0.87) < 1e-9)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_796_889_859))
        #expect(QuotaParsing.codexResponse(Data(QuotaSamples.codex.utf8), id: 3) == nil)
    }

    @Test func codexSignedOutOrWithoutLimitsIsNotShown() {
        #expect(QuotaParsing.codex(["id": 2, "error": ["code": -32600, "message": "not logged in"]]) == .unavailable)
        #expect(QuotaParsing.codex(["id": 2, "result": ["rateLimits": ["primary": NSNull(), "secondary": NSNull()]]]) == .unavailable)
        #expect(QuotaParsing.codex(["id": 2]) == .unreadable)
    }

    @Test func codexMainLimitWithoutAnIdIsNotListedTwice() {
        let window: [String: Any] = ["usedPercent": 13, "windowDurationMins": 10080, "resetsAt": 1_796_889_859]
        let main: [String: Any] = ["primary": window]
        let spark: [String: Any] = ["limitName": "Spark", "primary": ["usedPercent": 40, "windowDurationMins": 300]]
        let message: [String: Any] = ["id": 2, "result": ["rateLimits": main, "rateLimitsByLimitId": ["codex": main, "spark": spark]]]
        guard case .quota(let quota) = QuotaParsing.codex(message) else { Issue.record("not read"); return }
        #expect(quota.parts.map(\.name) == ["Spark"])
    }

    @Test func codexModelWithItsOwnLimitIsAPart() {
        let window: [String: Any] = ["usedPercent": 40, "windowDurationMins": 300, "resetsAt": 1_796_800_000]
        let main: [String: Any] = ["limitId": "codex", "primary": window, "secondary": NSNull()]
        let spark: [String: Any] = ["limitId": "spark", "limitName": "Spark", "primary": window]
        let message: [String: Any] = ["id": 2, "result": ["rateLimits": main, "rateLimitsByLimitId": ["codex": main, "spark": spark]]]
        guard case .quota(let quota) = QuotaParsing.codex(message) else { Issue.record("not read"); return }
        #expect(quota.own?.windows.first?.length == h5)
        #expect(quota.parts.map(\.name) == ["Spark"])
    }

    @Test func claudeAllModelsWithFableUnderIt() throws {
        let quota = try #require(QuotaParsing.claude(Data(QuotaSamples.claude.utf8)))
        #expect(quota.provider == .claude)
        let own = try #require(quota.own)
        #expect(own.windows.map(\.length) == [h5, week])
        #expect(abs(own.windows[0].remaining - 0.983) < 1e-9)
        #expect(abs(own.windows[1].remaining - 0.885) < 1e-9)
        #expect(abs(try #require(own.windows[0].resetsAt).timeIntervalSince(date("2026-12-09T11:50:00Z"))) < 0.1)
        #expect(quota.parts.map(\.name) == ["Fable"])
        #expect(quota.parts[0].windows == [QuotaWindow(length: week, remaining: 1, resetsAt: date("2026-12-13T17:00:00Z"))])
    }

    @Test func claudeWithOnlyTheListStillReads() throws {
        let list = #"{"limits":[{"kind":"session","percent":40,"resets_at":"2026-12-09T11:00:00Z"},{"kind":"weekly_all","percent_precise":20.5,"resets_at":null}]}"#
        let own = try #require(QuotaParsing.claude(Data(list.utf8))?.own)
        #expect(own.windows.map(\.length) == [h5, week])
        #expect(abs(own.windows[1].remaining - 0.795) < 1e-9)
        #expect(own.windows[1].resetsAt == nil)
        #expect(QuotaParsing.claude(Data(#"{"five_hour":null}"#.utf8)) == nil)
        #expect(QuotaParsing.claude(Data("<html>".utf8)) == nil)
    }

    @Test func retryAfterInSecondsOrAsADate() {
        let now = date("2026-12-09T08:00:00Z")
        #expect(QuotaParsing.retryAfter("120", now: now) == 120)
        #expect(QuotaParsing.retryAfter("Wed, 09 Dec 2026 08:10:00 GMT", now: now) == 600)
        #expect(QuotaParsing.retryAfter(nil, now: now) == nil)
        #expect(QuotaParsing.retryAfter("soon", now: now) == nil)
    }

    @Test func credentialsKeepOnlyTheAccessToken() throws {
        let item = #"{"claudeAiOauth":{"accessToken":"test-access","refreshToken":"test-refresh","expiresAt":1796806800000,"scopes":["user:inference"]}}"# + "\n"
        let credentials = try #require(ClaudeCredentials.parse(Data(item.utf8)))
        #expect(credentials.accessToken == "test-access")
        #expect(credentials.expiresAt == Date(timeIntervalSince1970: 1_796_806_800))
        #expect(!credentials.isExpired(at: Date(timeIntervalSince1970: 1_796_806_000)))
        #expect(credentials.isExpired(at: Date(timeIntervalSince1970: 1_796_806_790)))
        #expect(ClaudeCredentials.parse(Data(#"{"claudeAiOauth":{"accessToken":""}}"#.utf8)) == nil)
        #expect(ClaudeCredentials.parse(Data("{}".utf8)) == nil)
    }
}

/// The design's readings, 2026-12-08 18:33 in Los Angeles.
enum DesignReadings {
    static let now = Date(timeIntervalSince1970: 1_796_783_580)
    static func win(_ length: TimeInterval, _ left: Double, _ resetIn: TimeInterval?) -> QuotaWindow {
        QuotaWindow(length: length, remaining: left, resetsAt: resetIn.map { now.addingTimeInterval($0) })
    }
    static let gemini = QuotaPool(name: "Gemini", windows: [win(h5, 0.72, 9360), win(week, 0.15, 340_200)])
    static let claude = ProviderQuota(provider: .claude,
                                      own: QuotaPool(name: "Claude", windows: [win(h5, 0.90, 7020), win(week, 0.89, 397_620)]),
                                      parts: [QuotaPool(name: "Fable", windows: [win(week, 1, nil)])])
    static let codex = ProviderQuota(provider: .codex, own: QuotaPool(name: "Codex", windows: [win(week, 0.87, 106_279)]), parts: [])
    static let antigravity = ProviderQuota(provider: .antigravity, own: nil, parts: [
        gemini, QuotaPool(name: "Claude 与 GPT", windows: [win(h5, 1, nil), win(week, 1, nil)]),
    ])
    static func readings(at time: Date = now) -> [QuotaProvider: QuotaReading] {
        [.claude: QuotaReading(quota: claude, readAt: time), .codex: QuotaReading(quota: codex, readAt: time),
         .antigravity: QuotaReading(quota: antigravity, readAt: time)]
    }
}

struct QuotaWindowTests {
    let now = DesignReadings.now

    @Test func paceIsTheShareOfTimeLeft() throws {
        let gemini = DesignReadings.win(week, 0.15, 340_200)
        #expect(abs(try #require(gemini.pace(at: now)) - 0.5625) < 1e-9)
        #expect(gemini.isBehind(at: now))
        #expect(!DesignReadings.win(week, 0.89, 397_620).isBehind(at: now))
        // Within a sliver of the pace is not behind.
        #expect(!DesignReadings.win(week, 0.55, 340_200).isBehind(at: now))
        #expect(DesignReadings.win(week, 1, 340_200).pace(at: now) == nil)
    }

    @Test func aPassedResetMeansFullAgain() {
        let old = QuotaWindow(length: h5, remaining: 0.2, resetsAt: now.addingTimeInterval(-60))
        #expect(old.current(at: now) == QuotaWindow(length: h5, remaining: 1, resetsAt: nil))
        let running = DesignReadings.win(h5, 0.2, 600)
        #expect(running.current(at: now) == running)
    }

    @Test func remainingIsKeptBetweenNoneAndAll() {
        #expect(QuotaWindow(length: h5, remaining: 1.3, resetsAt: nil).remaining == 1)
        #expect(QuotaWindow(length: h5, remaining: -0.2, resetsAt: nil).remaining == 0)
    }

    @Test func aPoolShowsTheWindowFurthestBehind() {
        // Claude: 5 hours 90% with 39% of its time left, the week 89% with 66%: the week.
        #expect(DesignReadings.claude.own?.shown(at: now)?.length == week)
        #expect(DesignReadings.gemini.shown(at: now)?.length == week)
        let full = QuotaPool(name: "x", windows: [DesignReadings.win(h5, 1, nil), DesignReadings.win(week, 1, nil)])
        #expect(full.shown(at: now)?.isFull == true)
    }

    @Test func anEmptyWindowComesBeforeOneThatIsOnlyBehind() {
        let empty = DesignReadings.win(h5, 0, 5400)
        let behind = DesignReadings.win(week, 0.15, 340_200)
        let order = QuotaWindow.needsWatching(at: now)
        #expect(order(empty, behind))
        #expect(!order(behind, empty))
        #expect(order(behind, DesignReadings.win(week, 1, nil)))
    }
}

struct QuotaTextTests {
    let now = DesignReadings.now

    @Test func refillTimes() {
        #expect(QuotaText.refill(in: 397_620) == "4 天 14 小时后回满")
        #expect(QuotaText.refill(in: 2 * 86400 + 59) == "2 天后回满")
        #expect(QuotaText.refill(in: 7020) == "1 小时 57 分后回满")
        #expect(QuotaText.refill(in: 3600) == "1 小时后回满")
        #expect(QuotaText.refill(in: 30) == "1 分钟后回满")
    }

    @Test func windowNames() {
        #expect(QuotaText.windowName(h5) == "5 小时")
        #expect(QuotaText.windowName(week) == "每周")
        #expect(QuotaText.windowName(86400) == "每天")
        #expect(QuotaText.windowName(30 * 86400) == "30 天")
        #expect(QuotaText.windowName(2 * 3600) == "2 小时")
    }

    @Test func notes() {
        let gemini = DesignReadings.win(week, 0.15, 340_200)
        #expect(QuotaText.note(gemini, now: now) == "每周 · 3 天 22 小时后回满")
        // Every state says which window first.
        #expect(QuotaText.note(DesignReadings.win(week, 1, 340_200), now: now) == "每周 · 已满")
        #expect(QuotaText.note(DesignReadings.win(h5, 1, nil), now: now) == "5 小时 · 已满")
        #expect(QuotaText.note(DesignReadings.win(h5, 0, 5400), now: now) == "5 小时 · 1 小时 30 分后回满")
    }

    @Test func percentsAndAges() {
        #expect(QuotaText.percent(0.886) == "89")
        #expect(QuotaText.percent(0.004) == "0")
        #expect(QuotaText.percent(0.996) == "100")
        #expect(QuotaText.percent(1.2) == "100")
        #expect(QuotaText.windowName(15 * 60) == "15 分钟")
        #expect(QuotaText.windowName(3 * 86400) == "3 天")
        #expect(QuotaText.readAge(20 * 60) == "20 分钟前更新")
        #expect(QuotaText.readAge(3 * 3600 + 100) == "3 小时前更新")
        #expect(QuotaText.readAge(2 * 86400) == "2 天前更新")
    }
}

struct QuotaBoardTests {
    let now = DesignReadings.now

    @Test func theDesignsCardOpensWithALinePerProvider() {
        let board = QuotaBoard(readings: DesignReadings.readings(), now: now)
        #expect(board.lines.map(\.kind) == [.main, .main, .main])
        #expect(board.lines.map(\.name) == ["Claude", "Codex", "Antigravity"])
        // Antigravity's line is its tightest part, named in its tag; every note reads the same way.
        #expect(board.lines.map(\.note) == ["每周 · 4 天 14 小时后回满", "每周 · 1 天 5 小时后回满", "每周 · 3 天 22 小时后回满"])
        #expect(board.lines.map(\.tag) == [nil, nil, "Gemini"])
        #expect(board.lines.allSatisfy { !$0.stale })
        // Claude 89%, Codex 87%, Antigravity's tightest 15%: the same as the lines.
        #expect(board.glyph.map { $0.map { ($0 * 100).rounded() } } == [89, 87, 15])
        #expect(board.lines.map { ($0.window!.remaining * 100).rounded() } == [89, 87, 15])
        #expect(board.expandable == [.claude, .antigravity] && board.expanded == nil)
        // Each row 51 with 16 between providers; 20 above, 4 more under the last.
        let short: CGFloat = 20 + 3 * (51 + 16) + 4
        #expect(board.cardHeight == short)
        #expect(board.lines.allSatisfy { $0.endsGroup })
    }

    @Test func aProviderOpensToItsParts() {
        let claude = QuotaBoard(readings: DesignReadings.readings(), now: now, expanded: .claude)
        #expect(claude.lines.map(\.kind) == [.main, .sub, .main, .main])
        #expect(claude.lines.map(\.name) == ["Claude", "Fable", "Codex", "Antigravity"])
        #expect(claude.expanded == .claude)
        let antigravity = QuotaBoard(readings: DesignReadings.readings(), now: now, expanded: .antigravity)
        // With no quota of its own, Antigravity's row stays its tightest part, the parts under it.
        #expect(antigravity.lines.map(\.kind) == [.main, .main, .main, .sub, .sub])
        #expect(antigravity.lines.map(\.note) == ["每周 · 4 天 14 小时后回满", "每周 · 1 天 5 小时后回满",
                                                  "每周 · 3 天 22 小时后回满", "每周 · 3 天 22 小时后回满", "5 小时 · 已满"])
        #expect(antigravity.lines.map(\.tag) == [nil, nil, "Gemini", nil, nil])
        #expect(antigravity.lines.map(\.endsGroup) == [true, true, false, false, true])
        let tall: CGFloat = 20 + 67 + 67 + (51 + 12) + (44 + 10) + (44 + 16) + 4
        #expect(antigravity.cardHeight == tall)
        // Codex has no parts: nothing to open.
        let codex = QuotaBoard(readings: DesignReadings.readings(), now: now, expanded: .codex)
        #expect(codex.lines.count == 3 && codex.expanded == nil)
    }

    @Test func aClickFindsTheProviderUnderIt() {
        let board = QuotaBoard(readings: DesignReadings.readings(), now: now, expanded: .claude)
        // Claude 20..<83, Fable 83..<143, Codex 143..<210, Antigravity 210..<277.
        #expect(board.provider(atY: 30) == .claude)
        #expect(board.provider(atY: 120) == .claude)
        #expect(board.provider(atY: 150) == .codex)
        #expect(board.provider(atY: 250) == .antigravity)
        #expect(board.provider(atY: 5) == nil)
        #expect(board.provider(atY: 280) == nil)
    }

    @Test func providersNotShownLeaveNoRowButKeepTheirPlaceInTheGlyph() {
        let board = QuotaBoard(readings: [.codex: QuotaReading(quota: DesignReadings.codex, readAt: now)], now: now)
        #expect(board.lines.map(\.name) == ["Codex"])
        #expect(board.glyph.map { $0.map { ($0 * 100).rounded() } } == [nil, 87, nil])
        let short: CGFloat = 20 + 67 + 4
        #expect(board.cardHeight == short)
        // None signed in, or before the first reading: a blank row for each, three faint ladders.
        let none = QuotaBoard(readings: [:], now: now)
        #expect(none.lines.isEmpty && none.glyph == [nil, nil, nil])
        let blank: CGFloat = 20 + 3 * (51 + 16) + 4
        #expect(none.cardHeight == blank && QuotaBoard.placeholderHeight == blank)
    }

    @Test func anOldReadingSaysHowOld() {
        var readings = DesignReadings.readings()
        readings[.claude] = QuotaReading(quota: DesignReadings.claude, readAt: now.addingTimeInterval(-3 * 3600))
        let board = QuotaBoard(readings: readings, now: now, expanded: .claude)
        #expect(board.lines[0].stale && board.lines[1].stale && !board.lines[2].stale)
        #expect(board.lines[0].note == "每周 · 3 小时前更新")
        #expect(board.lines[1].note == "每周 · 3 小时前更新")
        readings[.antigravity] = QuotaReading(quota: DesignReadings.antigravity, readAt: now.addingTimeInterval(-3 * 3600))
        #expect(QuotaBoard(readings: readings, now: now).lines[2].note == "每周 · 3 小时前更新")
        let recent = QuotaBoard(readings: DesignReadings.readings(at: now.addingTimeInterval(-10 * 60)), now: now)
        #expect(recent.lines.allSatisfy { !$0.stale })
    }

    @Test func anEmptyWindowShowsAndDarkensItsRow() {
        var readings = DesignReadings.readings()
        let claude = ProviderQuota(provider: .claude,
                                   own: QuotaPool(name: "Claude", windows: [DesignReadings.win(h5, 0, 5400), DesignReadings.win(week, 0.41, 200_000)]),
                                   parts: [])
        readings[.claude] = QuotaReading(quota: claude, readAt: now)
        let board = QuotaBoard(readings: readings, now: now)
        #expect(board.lines[0].window?.length == h5)
        #expect(board.glyph.map { $0.map { ($0 * 100).rounded() } } == [0, 87, 15])
        #expect(board.lines[0].note == "5 小时 · 1 小时 30 分后回满")
        #expect(QuotaGlyph(remaining: board.glyph).lit == [0, 4, 1])
    }

    @Test func laddersAndDotsNeverHideWhatIsLeft() {
        // The glyph's five rungs: anything left lights one, none only when nothing is.
        #expect(QuotaGlyph(remaining: [0, 0.01, 0.5, 1, 1.2]).lit == [0, 1, 3, 5, 5])
        #expect(QuotaGlyph(remaining: [nil, 0.5, nil]).lit == [nil, 3, nil])
        // The card's dots too.
        #expect(QuotaBoard.litDots(0.004, of: 20) == 0)
        #expect(QuotaBoard.litDots(0.01, of: 20) == 1)
        #expect(QuotaBoard.litDots(0.5, of: 20) == 10)
        #expect(QuotaBoard.litDots(1.2, of: 20) == 20)
        // Redrawn only when a rung lights or goes out.
        #expect(QuotaGlyph(remaining: [0.5]) == QuotaGlyph(remaining: [0.55]))
        #expect(QuotaGlyph(remaining: [0.5]) != QuotaGlyph(remaining: [0.75]))
    }

    @Test func fullPartsFoldFirstWhenTheCardIsFull() {
        var readings = DesignReadings.readings()
        let claude = ProviderQuota(provider: .claude, own: DesignReadings.claude.own, parts: [
            QuotaPool(name: "Fable", windows: [DesignReadings.win(week, 1, nil)]),
            QuotaPool(name: "Opus", windows: [DesignReadings.win(week, 1, nil)]),
            QuotaPool(name: "Sonnet", windows: [DesignReadings.win(week, 0.55, 300_000)]),
        ])
        readings[.claude] = QuotaReading(quota: claude, readAt: now)
        let antigravity = ProviderQuota(provider: .antigravity, own: nil,
                                        parts: DesignReadings.antigravity.parts + [QuotaPool(name: "Image", windows: [DesignReadings.win(week, 1, nil)])])
        readings[.antigravity] = QuotaReading(quota: antigravity, readAt: now)
        // Claude, Sonnet, the folded line, Codex, Antigravity.
        let opened = QuotaBoard(readings: readings, now: now, expanded: .claude, space: 63 + 54 + 30 + 67 + 67)
        #expect(opened.lines.map(\.kind) == [.main, .sub, .folded, .main, .main])
        #expect(opened.lines.map(\.name) == ["Claude", "Sonnet", "Fable、Opus", "Codex", "Antigravity"])
        #expect(opened.lines[2].note == "已满")
        let board = QuotaBoard(readings: readings, now: now, expanded: .antigravity, space: 67 + 67 + 63 + 54 + 30)
        #expect(board.lines.map(\.kind) == [.main, .main, .main, .sub, .folded])
        #expect(board.lines.map(\.name) == ["Claude", "Codex", "Antigravity", "Gemini", "Claude 与 GPT、Image"])
        #expect(board.lines[4].note == "已满")
    }

    @Test func partsThatLeastNeedWatchingGoWhenFoldingIsNotEnough() {
        let parts = (0..<6).map { QuotaPool(name: "P\($0)", windows: [DesignReadings.win(week, 0.4 + 0.1 * Double($0), 300_000)]) }
        let readings = [QuotaProvider.antigravity: QuotaReading(quota: ProviderQuota(provider: .antigravity, own: nil, parts: parts), readAt: now)]
        let board = QuotaBoard(readings: readings, now: now, expanded: .antigravity, space: 63 + 3 * 54 + 30)
        #expect(board.lines.map(\.name) == ["Antigravity", "P0", "P1", "P2", ""])
        #expect(board.lines[4].kind == .folded && board.lines[4].note == "另 3 项")
    }
}

struct QuotaLedgerTests {
    let now = DesignReadings.now

    @Test func aFailedRefreshKeepsTheLastReading() {
        var ledger = QuotaLedger()
        ledger.apply(.read(DesignReadings.codex), for: .codex, at: now)
        ledger.apply(.failed, for: .codex, at: now.addingTimeInterval(300))
        #expect(ledger.readings[.codex] == QuotaReading(quota: DesignReadings.codex, readAt: now))
        ledger.apply(.failed, for: .claude, at: now)
        #expect(ledger.readings[.claude] == nil)
    }

    @Test func notInstalledOrSignedOutDropsIt() {
        var ledger = QuotaLedger()
        ledger.apply(.read(DesignReadings.codex), for: .codex, at: now)
        ledger.apply(.unavailable, for: .codex, at: now)
        #expect(ledger.readings.isEmpty)
        ledger.apply(.read(ProviderQuota(provider: .codex, own: nil, parts: [])), for: .codex, at: now)
        #expect(ledger.readings.isEmpty)
    }
}

struct ClaudeRenewalTests {
    let now = DesignReadings.now

    @Test func askedAtMostHourlyAndLessOftenWhileItDoesNotHelp() {
        var renewal = ClaudeRenewal()
        #expect(renewal.isDue(at: now))
        renewal.tried(at: now, renewed: false)
        #expect(!renewal.isDue(at: now.addingTimeInterval(59 * 60)))
        #expect(renewal.isDue(at: now.addingTimeInterval(3600)))
        // Two hours after a second miss, then four, up to eight.
        renewal.tried(at: now, renewed: false)
        #expect(renewal.notBefore == now.addingTimeInterval(2 * 3600))
        renewal.tried(at: now, renewed: false)
        renewal.tried(at: now, renewed: false)
        renewal.tried(at: now, renewed: false)
        #expect(renewal.notBefore == now.addingTimeInterval(8 * 3600))
        // A renewal that worked starts over at an hour.
        renewal.tried(at: now, renewed: true)
        #expect(renewal.notBefore == now.addingTimeInterval(3600))
        renewal.tried(at: now, renewed: false)
        #expect(renewal.notBefore == now.addingTimeInterval(3600))
    }
}

struct ToolTests {
    @Test func usualFoldersComeBeforeThePath() {
        let found: Set<String> = ["/Users/me/.local/bin/agy", "/usr/bin/agy", "/opt/homebrew/bin/codex"]
        let locate = { (name: String) in
            ToolLocator.locate(name, home: "/Users/me", path: "/usr/bin:/bin", isExecutable: found.contains)?.path
        }
        #expect(locate("agy") == "/Users/me/.local/bin/agy")
        #expect(locate("codex") == "/opt/homebrew/bin/codex")
        #expect(locate("claude") == nil)
    }

    @Test func theToolsFolderLeadsItsPath() {
        let env = Command.environment(for: URL(fileURLWithPath: "/Users/me/.local/bin/agy"), home: "/Users/me", adding: ["X": "1"])
        #expect(env["PATH"]?.hasPrefix("/Users/me/.local/bin:/opt/homebrew/bin:") == true)
        #expect(env["X"] == "1")
    }

    @Test func runsAToolAndReadsItsOutput() async throws {
        let out = try await Command.run(URL(fileURLWithPath: "/bin/echo"), ["hello"], environment: [:], timeout: 5)
        #expect(String(decoding: out, as: UTF8.self) == "hello\n")
    }

    @Test func aFailingToolIsAnError() async {
        await #expect(throws: Command.Failure.exited(1)) {
            try await Command.run(URL(fileURLWithPath: "/usr/bin/false"), [], environment: [:], timeout: 5)
        }
    }

    @Test func aToolPastItsTimeIsStopped() async {
        let start = Date.now
        await #expect(throws: Command.Failure.timedOut) {
            try await Command.run(URL(fileURLWithPath: "/bin/sleep"), ["10"], environment: [:], timeout: 0.3)
        }
        #expect(Date.now.timeIntervalSince(start) < 3)
    }

    @Test func runsLeaveNoFilesOpen() async throws {
        func open() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }
        let before = open()
        for _ in 0..<100 {
            _ = try await Command.run(URL(fileURLWithPath: "/bin/echo"), ["x"], environment: [:], timeout: 5)
            _ = try await Command.run(URL(fileURLWithPath: "/bin/cat"), [], environment: [:], input: Data("x\n".utf8),
                                      timeout: 5, until: { $0.contains(UInt8(ascii: "\n")) })
        }
        // Each leaking run would hold two; other tests running alongside may hold a few.
        #expect(open() - before < 20)
    }

    @Test func aServerIsStoppedOnceItHasAnswered() async throws {
        // `cat` echoes its input and would wait for more forever.
        let out = try await Command.run(URL(fileURLWithPath: "/bin/cat"), [], environment: [:], input: Data("ping\n".utf8),
                                        timeout: 5, until: { $0.contains(UInt8(ascii: "\n")) })
        #expect(String(decoding: out, as: UTF8.self) == "ping\n")
    }
}
