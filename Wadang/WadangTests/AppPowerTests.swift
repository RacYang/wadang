import Darwin
import Foundation
import Testing
@testable import Wadang

struct AppGroupingTests {
    @Test func helpersInsideAnAppCountForTheApp() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(AppGrouping.outermostApp(in: helper) == "/Applications/Google Chrome.app")
        #expect(AppGrouping.outermostApp(in: "/Applications/Claude.app") == "/Applications/Claude.app")
        #expect(AppGrouping.outermostApp(in: "/opt/homebrew/bin/ollama") == nil)
        #expect(AppGrouping.outermostApp(in: "/Users/me/tools.apps/run") == nil)
    }

    private let table: [Int32: ProcessFacts] = [
        100: ProcessFacts(parent: 1, path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"),
        101: ProcessFacts(parent: 100, path: "/usr/bin/login"),
        102: ProcessFacts(parent: 101, path: "/bin/zsh"),
        103: ProcessFacts(parent: 102, path: "/usr/bin/yes"),
        200: ProcessFacts(parent: 1, path: "/opt/homebrew/Cellar/ollama/0.9/bin/ollama"),
        300: ProcessFacts(parent: 1, path: "/usr/libexec/fontd"),
        400: ProcessFacts(parent: 401, path: "/usr/bin/a"),
        401: ProcessFacts(parent: 400, path: "/usr/bin/b"),
    ]

    private func group(_ pid: Int32) -> AppGroup {
        AppGrouping.group(of: pid) { table[$0] }
    }

    @Test func commandsCountForTheAppThatRanThem() {
        #expect(group(103) == .app("/System/Applications/Utilities/Terminal.app"))
    }

    @Test func toolsOutsideAppsStandAloneAndSystemProcessesDoNot() {
        #expect(group(200) == .tool("ollama"))
        #expect(group(300) == .system)
        #expect(group(999) == .system)
    }

    @Test func aParentLoopEnds() {
        #expect(group(400) == .system)
    }
}

struct AppUseMeterTests {
    private let chrome = AppGroup.app("/Applications/Google Chrome.app")
    private let terminal = AppGroup.app("/System/Applications/Utilities/Terminal.app")
    private func key(_ pid: Int32, _ start: UInt64 = 1) -> ProcessKey { ProcessKey(pid: pid, start: start) }

    @Test func wattsAreEnergyOverTimeSummedPerApp() {
        var meter = AppUseMeter()
        let groups = [key(1): chrome, key(2): chrome, key(3): terminal]
        meter.add([key(1): 0, key(2): 0, key(3): 0], groups: groups, at: 0)
        #expect(meter.use().isEmpty)
        // 2 s: Chrome's two processes 3 J + 1 J, Terminal 1 J.
        meter.add([key(1): 3_000_000_000, key(2): 1_000_000_000, key(3): 1_000_000_000], groups: [:], at: 2)
        let use = meter.use()
        #expect(use.map(\.group) == [chrome, terminal])
        #expect(abs(use[0].amount - 2) < 1e-9)
        #expect(abs(use[1].amount - 0.5) < 1e-9)
    }

    @Test func theWindowSlides() {
        var meter = AppUseMeter(window: 10)
        for (t, joules) in [(0.0, 0.0), (5, 50), (10, 100), (15, 100), (20, 100)] {
            meter.add([key(1): UInt64(joules * 1e9)], groups: t == 0 ? [key(1): chrome] : [:], at: t)
        }
        // From 10 s to 20 s nothing was used.
        #expect(meter.use().first?.amount ?? 0 < 1e-9)
    }

    @Test func aProcessThatStartedInsideTheWindowCountsFromItsFirstSample() {
        var meter = AppUseMeter()
        meter.add([key(1): 0], groups: [key(1): chrome], at: 0)
        meter.add([key(1): 0, key(2): 0], groups: [key(2): terminal], at: 2)
        meter.add([key(1): 0, key(2): 2_000_000_000], groups: [:], at: 4)
        #expect(meter.use(floor: 0.05).map(\.group) == [terminal])
        #expect(abs(meter.use()[0].amount - 1) < 1e-9)
    }

    @Test func aReusedPidIsANewProcess() {
        var meter = AppUseMeter()
        meter.add([key(7, 1): 9_000_000_000], groups: [key(7, 1): chrome], at: 0)
        // The pid now belongs to a new process with a small counter: no negative or huge watts.
        meter.add([key(7, 2): 1_000_000_000], groups: [key(7, 2): terminal], at: 2)
        #expect(meter.use().isEmpty)
        #expect(meter.ungrouped([key(7, 1)]) == [key(7, 1)])
    }

    @Test func idleAppsAreLeftOut() {
        var meter = AppUseMeter()
        meter.add([key(1): 0, key(2): 0], groups: [key(1): chrome, key(2): terminal], at: 0)
        meter.add([key(1): 50_000_000, key(2): 2_000_000_000], groups: [:], at: 2)
        #expect(meter.use(floor: 0.05).map(\.group) == [terminal])
    }
}

struct UseRingTests {
    private let xcode = AppGroup.app("/Applications/Xcode.app")
    private let chrome = AppGroup.app("/Applications/Google Chrome.app")
    private let claude = AppGroup.app("/Applications/Claude.app")
    private let figma = AppGroup.app("/Applications/Figma.app")

    private func covered(_ ring: UseRing) -> Int {
        ring.runs.reduce(0) { $0 + $1.count } + ring.runs.count - 1
    }

    @Test func topThreeAppsAndTheRestFillTheRingInProportion() {
        let ring = UseRing(load: 14, apps: [(xcode, 4.6), (chrome, 2.1), (claude, 1.3), (figma, 0.6)], ticks: 60)
        #expect(ring.runs.map(\.group) == [xcode, chrome, claude, nil])
        #expect(ring.runs.map(\.count) == [19, 9, 5, 24])
        #expect(ring.runs.map(\.start) == [0, 20, 30, 36])
        #expect(abs(ring.runs[3].amount - 6) < 1e-9)
        #expect(covered(ring) == 60)
    }

    @Test func aSmallAppStillGetsOneTickAtTrueScale() {
        let ring = UseRing(load: 40, apps: [(xcode, 31), (chrome, 1.5), (claude, 0.2)], ticks: 60)
        #expect(ring.runs.map(\.group) == [xcode, chrome, claude, nil])
        #expect(ring.runs.map(\.count) == [44, 2, 1, 10])
        #expect(ring.runs.map(\.start) == [0, 45, 48, 50])
        #expect(abs(ring.runs[3].amount - 7.3) < 1e-9)
        #expect(covered(ring) == 60)
    }

    /// Measured on a quiet Mac: 11W in all, the apps' CPU well under a watt.
    @Test func aQuietMacIsAFewAppTicksAndTheScreenAndSystem() {
        let ring = UseRing(load: 11.07, apps: [(claude, 0.34), (.system, 0.2), (chrome, 0.07)], ticks: 60)
        #expect(ring.runs.map(\.group) == [claude, chrome, nil])
        #expect(ring.runs.map(\.count) == [2, 1, 55])
        #expect(abs(ring.runs[2].amount - 10.66) < 1e-9)
        #expect(covered(ring) == 60)
    }

    @Test func appsAboveTheTotalShareTheRingWithNoRest() {
        let ring = UseRing(load: 5, apps: [(xcode, 4), (chrome, 2)], ticks: 60)
        #expect(ring.runs.map(\.group) == [xcode, chrome])
        #expect(ring.runs.map(\.count) == [39, 20])
        #expect(covered(ring) == 60)
    }

    @Test func nothingMeasuredYetIsAllRest() {
        let ring = UseRing(load: 9, apps: [], ticks: 60)
        #expect(ring.runs == [UseRing.Run(group: nil, amount: 9, start: 0, count: 60)])
        #expect(UseRing(load: 0, apps: [], ticks: 60).runs.count == 1)
    }
}

struct CPUUseTests {
    private let xcode = AppGroup.app("/Applications/Xcode.app")
    private let chrome = AppGroup.app("/Applications/Google Chrome.app")

    @Test func theFiguresAddUpToTheMacs() {
        // 1.84 and 0.93 of ten cores are 18% and 9% of the Mac; 0.04 is 0.4%.
        let ring = AppUse.cpuRing(percent: 38, apps: [(xcode, 1.84), (.system, 1.2), (chrome, 0.93), (.tool("ollama"), 0.04)], cores: 10)
        #expect(ring.runs.map(\.group) == [xcode, chrome, .tool("ollama"), nil])
        #expect(ring.runs.map(\.amount).map { ($0 * 10).rounded() / 10 } == [18, 9, 0.4, 10.6])
        #expect(ring.runs.reduce(0) { $0 + $1.count } + ring.runs.count - 1 == UseScale.ticks)
        // Nothing to show of it: it is in the rest.
        #expect(AppUse.cpuRing(percent: 5, apps: [(xcode, 0.004)], cores: 10).runs.map(\.group) == [nil])
    }

    @Test func percentsHaveADecimalBelowOneAndWattsBelowTen() {
        let ring = UseRing(load: 38, apps: [(xcode, 4.6)], ticks: UseScale.ticks)
        #expect(AppUse(measure: .percent, ring: ring, names: [:]).figure(4.6) == "5")
        #expect([0, 0.4, 0.97].map(AppUse(measure: .percent, ring: ring, names: [:]).figure) == ["0", "0.4", "1"])
        #expect(AppUse(measure: .watts, ring: ring, names: [:]).figure(4.6) == "4.6")
        #expect(AppUse(measure: .watts, ring: ring, names: [:]).figure(31.2) == "31")
    }

    /// The kernel's CPU times come in its own clock ticks, not nanoseconds.
    @Test func cpuTimeIsInNanoseconds() throws {
        func own() throws -> UInt64 { try #require(ProcessUseReader.counts(.cpuTime).first { $0.key.pid == getpid() }?.value) }
        let before = try own(), start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 200_000_000 {}
        // Other threads of the test host add some.
        #expect((190_000_000...2_000_000_000).contains(try own() - before))
    }
}

struct ProcessUseReaderTests {
    @Test func readsThisProcessAndPlacesItInsideTheApp() throws {
        for measure in [ProcessUseReader.Measure.energy, .cpuTime] {
            #expect(ProcessUseReader.counts(measure).keys.contains { $0.pid == getpid() })
        }
        let facts = try #require(ProcessUseReader.facts(of: getpid()))
        #expect(AppGrouping.outermostApp(in: facts.path)?.hasSuffix("Wadang.app") == true)
    }
}

struct SandboxMigrationTests {
    private let scratch = ScratchDefaults()

    private func container(_ values: [String: Any]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "WadangTests-\(UUID().uuidString).plist")
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: url)
        return url
    }

    @Test func copiesTheOldSettingsOnceAndKeepsNewerOnes() throws {
        let store = scratch.defaults
        store.set("Europe/Paris", forKey: "updateAvailable")
        let source = try container(["clockTimeZone": "Asia/Tokyo", "updateAvailable": "old"])
        defer { try? FileManager.default.removeItem(at: source) }

        SandboxMigration.run(defaults: store, source: source)
        #expect(store.string(forKey: "clockTimeZone") == "Asia/Tokyo")
        #expect(store.string(forKey: "updateAvailable") == "Europe/Paris")

        // Once done, a later choice is not overwritten by the container again.
        store.set("America/New_York", forKey: "clockTimeZone")
        SandboxMigration.run(defaults: store, source: source)
        #expect(store.string(forKey: "clockTimeZone") == "America/New_York")
    }

    @Test func noContainerMeansNothingToCopy() {
        let store = scratch.defaults
        let missing = FileManager.default.temporaryDirectory.appending(path: "WadangTests-missing-\(UUID().uuidString).plist")
        SandboxMigration.run(defaults: store, source: missing)
        #expect(store.bool(forKey: SandboxMigration.doneKey))
        #expect(store.string(forKey: "clockTimeZone") == nil)
    }

    @Test func anUnreadableContainerIsTriedAgainLater() throws {
        let store = scratch.defaults
        let directory = FileManager.default.temporaryDirectory.appending(path: "WadangTests-dir-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        SandboxMigration.run(defaults: store, source: directory)
        #expect(!store.bool(forKey: SandboxMigration.doneKey))
    }
}
