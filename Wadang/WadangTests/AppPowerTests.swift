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
    private func spent(_ energy: [ProcessKey: UInt64]) -> [ProcessKey: ProcessUse] { energy.mapValues { ProcessUse(energy: $0) } }
    private func key(_ pid: Int32, _ start: UInt64 = 1) -> ProcessKey { ProcessKey(pid: pid, start: start) }

    @Test func wattsAreEnergyOverTimeSummedPerApp() {
        var meter = AppUseMeter()
        let groups = [key(1): chrome, key(2): chrome, key(3): terminal]
        meter.add(spent([key(1): 0, key(2): 0, key(3): 0]), groups: groups, at: 0)
        #expect(meter.use(.power).isEmpty)
        // 2 s: Chrome's two processes 3 J + 1 J, Terminal 1 J.
        meter.add(spent([key(1): 3_000_000_000, key(2): 1_000_000_000, key(3): 1_000_000_000]), groups: [:], at: 2)
        let use = meter.use(.power)
        #expect(use.map(\.group) == [chrome, terminal])
        #expect(abs(use[0].amount - 2) < 1e-9)
        #expect(abs(use[1].amount - 0.5) < 1e-9)
    }

    @Test func theWindowSlides() {
        var meter = AppUseMeter(window: 10)
        for (t, joules) in [(0.0, 0.0), (5, 50), (10, 100), (15, 100), (20, 100)] {
            meter.add(spent([key(1): UInt64(joules * 1e9)]), groups: t == 0 ? [key(1): chrome] : [:], at: t)
        }
        // From 10 s to 20 s nothing was used.
        #expect(meter.use(.power).first?.amount ?? 0 < 1e-9)
    }

    @Test func aProcessThatStartedInsideTheWindowCountsFromItsFirstSample() {
        var meter = AppUseMeter()
        meter.add(spent([key(1): 0]), groups: [key(1): chrome], at: 0)
        meter.add(spent([key(1): 0, key(2): 0]), groups: [key(2): terminal], at: 2)
        meter.add(spent([key(1): 0, key(2): 2_000_000_000]), groups: [:], at: 4)
        #expect(meter.use(.power, floor: 0.05).map(\.group) == [terminal])
        #expect(abs(meter.use(.power)[0].amount - 1) < 1e-9)
    }

    @Test func aReusedPidIsANewProcess() {
        var meter = AppUseMeter()
        meter.add(spent([key(7, 1): 9_000_000_000]), groups: [key(7, 1): chrome], at: 0)
        // The pid now belongs to a new process with a small counter: no negative or huge watts.
        meter.add(spent([key(7, 2): 1_000_000_000]), groups: [key(7, 2): terminal], at: 2)
        #expect(meter.use(.power).isEmpty)
        #expect(meter.ungrouped([key(7, 1)]) == [key(7, 1)])
    }

    @Test func idleAppsAreLeftOut() {
        var meter = AppUseMeter()
        meter.add(spent([key(1): 0, key(2): 0]), groups: [key(1): chrome, key(2): terminal], at: 0)
        meter.add(spent([key(1): 50_000_000, key(2): 2_000_000_000]), groups: [:], at: 2)
        #expect(meter.use(.power, floor: 0.05).map(\.group) == [terminal])
    }

    @Test func oneReadingGivesTheCPUAndTheMemoryToo() {
        var meter = AppUseMeter()
        let groups = [key(1): chrome, key(2): chrome, key(3): terminal]
        meter.add([key(1): .init(footprint: 3), key(2): .init(footprint: 4), key(3): .init(footprint: 9)], groups: groups, at: 0)
        // The memory is there at once.
        #expect(meter.memory() == [.init(group: terminal, amount: 9), .init(group: chrome, amount: 7)] && meter.use(.cpu).isEmpty)
        meter.add([key(1): .init(cpuTime: 3_000_000_000), key(3): .init(cpuTime: 1_000_000_000)], groups: [:], at: 2)
        #expect(meter.use(.cpu).map(\.amount) == [1.5, 0.5])
    }
}

struct AppUseTests {
    private let xcode = AppGroup.app("/Applications/Xcode.app"), chrome = AppGroup.app("/Applications/Google Chrome.app"), claude = AppGroup.app("/Applications/Claude.app")
    private let figma = AppGroup.app("/Applications/Figma.app"), tool = AppGroup.tool("ollama")
    private var names: [AppGroup: String] { [xcode: "Xcode", chrome: "Chrome", claude: "Claude", figma: "Figma", tool: "ollama"] }
    private func amounts(_ list: [(AppGroup, Double)]) -> [AppUseMeter.Amount] { list.map { .init(group: $0.0, amount: $0.1) } }
    private func lines(_ shares: [AppUse.Share]) -> [String] { shares.map { "\($0.name) \($0.figure)" } }

    @Test func theCPUFiguresAddUpToTheMacs() {
        // 1.84 and 0.93 of ten cores are 18% and 9% of the Mac; 0.04 is 0.4%.
        let use = AppUse(cores: amounts([(xcode, 1.84), (.system, 1.2), (chrome, 0.93), (tool, 0.04)]), names: names)
        #expect(lines(use.cpu(of: 38, cores: 10)) == ["Xcode 18", "Chrome 9", "ollama 0.4", "其他 11"])
        #expect(abs(use.cpu(of: 38, cores: 10).reduce(0) { $0 + $1.share } - 0.38) < 1e-9)
        // What would show as nothing is in the rest.
        #expect(lines(AppUse(cores: amounts([(xcode, 0.004)]), names: names).cpu(of: 5, cores: 10)) == ["其他 5"])
        // Not measured yet.
        #expect(AppUse().cpu(of: 38, cores: 10).isEmpty)
    }

    @Test func thePowerIsTheThreeHighestAndTheRest() {
        let use = AppUse(watts: amounts([(xcode, 4.6), (chrome, 2.1), (claude, 1.3), (figma, 0.6)]), names: names)
        #expect(lines(use.power(of: 14)) == ["Xcode 4.6", "Chrome 2.1", "Claude 1.3", "其他 6"])
        // More than the Mac's own figure for a moment: no rest, and the strips share the whole.
        let over = use.power(of: 5)
        #expect(over.count == 3 && !over.contains(where: \.isRest) && abs(over.reduce(0) { $0 + $1.share } - 1) < 1e-9)
    }

    @Test func theMemoryIsTheFourThatHoldMostWithNoRest() {
        let gigabyte = Double(1 << 30)
        let use = AppUse(bytes: amounts([(.system, 20), (chrome, 13.8), (xcode, 9.2), (figma, 4.1), (claude, 1.26), (tool, 0.4)].map { ($0.0, $0.1 * gigabyte) }), names: names)
        let shares = use.memory(of: 48 << 30)
        #expect(lines(shares) == ["Chrome 14", "Xcode 9.2", "Figma 4.1", "Claude 1.3"] && abs(shares[0].share - 13.8 / 48) < 1e-9)
    }
}

struct ProcessUseReaderTests {
    /// The kernel's CPU times come in its own clock ticks, not nanoseconds.
    @Test func cpuTimeIsInNanoseconds() throws {
        /// Seconds, as the system counts them for this process.
        func system() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let before = system(), own = try #require(ProcessUseReader.uses().first { $0.key.pid == getpid() }?.value.cpuTime), after = system()
        #expect((before - 0.01...after + 0.01).contains(Double(own) / 1e9))
    }

    @Test func readsThisProcessAndPlacesItInsideTheApp() throws {
        let own = try #require(ProcessUseReader.uses().first { $0.key.pid == getpid() }?.value)
        #expect(own.cpuTime > 0 && own.footprint > 1 << 20)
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
