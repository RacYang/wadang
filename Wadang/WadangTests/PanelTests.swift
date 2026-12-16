import CoreGraphics
import Foundation
import Testing
@testable import Wadang

struct ModuleChoiceTests {
    private let scratch = ScratchDefaults()

    @Test func allUntilAChoiceIsSaved() {
        #expect(!ModuleChoice.isSaved(in: scratch.defaults))
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
        ModuleChoice.save([.battery, .quota], to: scratch.defaults)
        // Always in the menu bar's order.
        #expect(ModuleChoice.load(from: scratch.defaults) == [.quota, .battery])
        scratch.defaults.set(["nothing known"], forKey: ModuleChoice.defaultsKey)
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
    }

    /// 1.0.6 saved only what was chosen of its three modules.
    @Test func aChoiceFromBeforeTheNewModulesKeepsWhatWasOffAndShowsTheNewOnes() {
        scratch.defaults.set(["quota", "clock", "battery"], forKey: ModuleChoice.defaultsKey)
        #expect(ModuleChoice.load(from: scratch.defaults) == Module.allCases)
        scratch.defaults.set(["battery"], forKey: ModuleChoice.defaultsKey)
        let upgraded = ModuleChoice.load(from: scratch.defaults)
        #expect(upgraded == [.network, .load, .battery])
        // From the first choice made after that, a new module turned off stays off.
        ModuleChoice.save(ModuleChoice.toggled(upgraded, .network, hasBattery: true), to: scratch.defaults)
        #expect(ModuleChoice.load(from: scratch.defaults) == [.load, .battery])
    }

    @Test func theLastOneStays() {
        #expect(ModuleChoice.toggled([.quota, .clock], .clock, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.quota], .quota, hasBattery: true) == [.quota])
        #expect(ModuleChoice.toggled([.battery], .clock, hasBattery: true) == [.clock, .battery])
    }

    @Test func aMacWithoutABatteryNeverShowsItAndIsNeverEmpty() {
        #expect(ModuleChoice.shown(Module.allCases, hasBattery: false) == [.quota, .network, .clock, .load])
        #expect(ModuleChoice.shown([.battery], hasBattery: false) == [.clock])
        #expect(ModuleChoice.toggled([.clock, .battery], .clock, hasBattery: false) == [.clock, .battery])
    }

    @Test func aQuotaWithNoProviderSignedInIsLeftOutUnlessItIsAlone() {
        #expect(ModuleChoice.visible([.quota, .clock], quotaIsAbsent: true) == [.clock])
        #expect(ModuleChoice.visible([.quota], quotaIsAbsent: true) == [.quota])
        #expect(ModuleChoice.visible([.quota, .clock], quotaIsAbsent: false) == [.quota, .clock])
    }
}

/// Every choice of blocks.
private let choices: [[Block]] = (0..<16).map { bits in Block.allCases.filter { bits >> $0.rawValue & 1 == 1 } }

struct PanelLayoutTests {
    @Test func theFirstIsBigOnTheLeftAndTheRestAreUnderTheTime() {
        let all = PanelLayout([.quota, .battery, .network, .load], hasTime: true)
        #expect(all.size == CGSize(width: 424, height: 288))
        #expect(all.places.map(\.block) == [.load, .network, .battery, .quota] && all.places.map(\.role) == [.big, .wide, .small, .small])
        #expect(PanelLayout([.quota, .network], hasTime: true).places.map(\.block) == [.network, .quota])
        // One alone, and only the time.
        #expect(PanelLayout([.quota], hasTime: true).size == CGSize(width: 224, height: 288))
        #expect(PanelLayout([], hasTime: true).size == CGSize(width: 224, height: 96))
    }

    @Test func everyWindowIsOnTheCardAndApartFromTheOthers() {
        for blocks in choices {
            for hasTime in [true, false] where hasTime || !blocks.isEmpty {
                let layout = PanelLayout(blocks, hasTime: hasTime), card = CGRect(origin: .zero, size: layout.size).insetBy(dx: 10, dy: 10)
                for (i, place) in layout.places.enumerated() {
                    #expect(card.contains(place.box) && place.span > 20)
                    #expect(layout.places.dropFirst(i + 1).allSatisfy { !$0.box.insetBy(dx: -7, dy: -7).intersects(place.box) })
                    if hasTime, let time = layout.timeLine, place.box.maxX > time.left { #expect(place.box.minY >= 50) }
                }
            }
        }
    }
}

struct WindowShapesTests {
    /// Nothing drawn for a window shows past the card's edge, and nothing is missing in its hole.
    @Test func whatIsDrawnForAWindowFillsItsHoleAndStaysOnTheCard() {
        for first in Block.allCases {
            for blocks in [[first], Block.allCases.filter { $0 >= first }] {
                for hasTime in [true, false] {
                    let layout = PanelLayout(blocks, hasTime: hasTime), card = PanelScene.card(layout.size)
                    for place in layout.places {
                        let shapes = WindowShapes(place: place)
                        #expect(shapes.clipPath.subtracting(card).isEmpty, "\(place.block) of \(blocks)")
                        #expect(shapes.hole.subtracting(shapes.clipPath).isEmpty, "\(place.block) of \(blocks)")
                    }
                }
            }
        }
    }
}

/// The figures a block can show, from nothing to everything, with the longest names.
struct PanelInkTests {
    private static let faces: [BlockFace] = {
        func face(_ block: Block, _ figure: String, _ name: String, _ leader: BlockFace.Leader? = nil) -> BlockFace {
            BlockFace(block: block, figure: .number(figure), name: name, leader: leader, opens: block == .network ? nil : .quota, spoken: "")
        }
        let links: [NetStatus.Link] = [.init(kind: .wifi(bars: 3)), .init(kind: .wired), .init(kind: .wifi(bars: 1), isTunneled: true)]
        return ["0", "5", "34", "89", "100"].map { face(.load, $0, "CPU", .init(name: "Google Chrome Helper", amount: "71")) }
            + [face(.load, "97", "内存压力", .init(name: "Google Chrome", amount: "14 GB")), .load(nil, use: nil)]
            + [0.0, 4e3, 1.2e6, 1.2e7, 9.4e8, 4e9].flatMap { speed in links.map { .network(.online($0, down: NetSpeed(speed), up: NetSpeed(0))) } }
            + [.network(.offline), .network(nil)]
            + ["0", "62", "100"].map { face(.battery, $0, "电池") }
            + ["Claude", "Codex", "Antigravity"].flatMap { name in ["0", "62", "100"].map { face(.quota, $0, name) } }
            + [BlockFace(block: .quota, tone: .faint, name: "额度", spoken: "")]
    }()

    /// Words are read against the eave; its lowest edge runs through nothing.
    @Test func wordsAreOnTheEaveAndApart() {
        for blocks in choices {
            for hasTime in [true, false] {
                for place in PanelLayout(blocks, hasTime: hasTime).places {
                    for face in Self.faces where face.block == place.block {
                        let paths = PanelInk(theme: .light).block(face, at: place).map(\.path), boxes = paths.map(\.boundingBoxOfPath)
                        let room = CGRect(x: place.box.minX + 4, y: place.box.minY, width: place.box.width - 8, height: place.role.eave - 6)
                        for (i, box) in boxes.enumerated() {
                            #expect(room.contains(box), "\(blocks) \(face.figure) \(face.name) \(box)")
                            // The arcs of one sign are round each other, so what counts is the paper, not its box.
                            for (other, path) in zip(boxes, paths).dropFirst(i + 1) where other.intersects(box) {
                                #expect(path.intersection(paths[i]).isEmpty, "\(blocks) \(face.figure) \(face.name)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func aLongNameKeepsItsDistanceFromAFullFigure() {
        for place in PanelLayout([.network, .quota], hasTime: true).places.dropFirst() {
            let boxes = PanelInk(theme: .light).block(BlockFace(block: .quota, figure: .number("100"), name: "Antigravity", opens: .quota, spoken: ""), at: place).map(\.path.boundingBoxOfPath)
            #expect(boxes[1].minX - boxes[0].maxX > 6)
        }
    }

    /// What rises stands as high as its reading, to a point, and nothing in the window stands higher.
    @Test func whatRisesStandsAtItsReading() {
        for blocks in choices {
            for place in PanelLayout(blocks, hasTime: true).places {
                for level in stride(from: 0.03, through: 1, by: 0.01) {
                    let sheets = WindowShapes(place: place).sheets(level, second: place.block == .network ? min(level, 0.3) : place.block == .battery ? max(0, level - 0.08) : nil)
                    let front = sheets.front.boundingBoxOfPath.minY, back = sheets.back.boundingBoxOfPath.minY
                    let main = place.block == .battery ? back : front, other = place.block == .battery ? front : back
                    #expect(abs(main - place.height(of: level)) < 1 && other >= main - 0.5, "\(place.block) \(place.role) \(level)")
                }
            }
        }
    }

    @Test func nothingReadAndNothingLeftRiseNowhere() {
        for place in PanelLayout(Block.allCases, hasTime: true).places {
            for level in [nil, 0.0] {
                let sheets = WindowShapes(place: place).sheets(level)
                #expect(min(sheets.front.boundingBoxOfPath.minY, sheets.back.boundingBoxOfPath.minY) >= place.box.maxY)
            }
        }
    }

    /// 4.5 to 1 for every word, and 3 to 1 for what rises against what is behind it, light and dark.
    @Test func wordsStandOutFromTheirPaper() {
        func light(_ color: PaperColor) -> Double {
            let parts = color.cg.components!.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        func contrast(_ a: PaperColor, _ b: PaperColor) -> Double { (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05) }
        for theme in [PaperTheme.light, .dark] {
            for window in [theme.load, theme.network, theme.battery, theme.quota, theme.alert, theme.faint] { #expect(contrast(theme.on, window.eave) >= 4.5) }
            for (name, window) in [("load", theme.load), ("network", theme.network), ("battery", theme.battery), ("quota", theme.quota), ("alert", theme.alert)] {
                #expect(contrast(window.front, window.floor) >= 3, "\(name) \(theme.isDark)")
            }
            #expect(contrast(theme.ink, theme.card) >= 4.5 && contrast(theme.dim, theme.card) >= 4.5)
        }
    }
}

struct PanelSeatTests {
    private func seat(_ blocks: [Block], _ clock: ClockFace? = ClockFace(time: "14:32", city: "洛杉矶")) -> PanelSeat? {
        PanelContent(faces: blocks.map { BlockFace(block: $0, name: "", spoken: "") }, clock: clock).seat
    }

    @Test func itSitsBehindTheFirstWindowUnderTheTime() throws {
        for blocks in choices where !blocks.isEmpty {
            let seat = try #require(seat(blocks)), box = PanelLayout(blocks, hasTime: true).places[blocks.count > 1 ? 1 : 0].box
            #expect(box.minX < seat.middle.x - 21 && seat.middle.x + 21 < box.maxX)
            // It shows its upper part and stays on the card.
            #expect(seat.middle.y < seat.ledge && seat.middle.y - 21 > 4)
        }
    }

    @Test func withNoRoomItStaysInTheMenuBar() {
        #expect(seat([]) == nil && seat(Block.allCases, nil) == nil)
        // Four characters fit, five do not.
        for (city, fits) in [("东", true), ("上海", true), ("洛杉矶", true), ("温哥华市", true), ("约翰内斯堡", false), ("布宜诺斯艾利斯", false)] {
            #expect((seat(Block.allCases, ClockFace(time: "20:08", city: city)) != nil) == fits, "\(city)")
        }
    }
}

struct PanelListTests {
    private let load = LoadStatus(cpu: 38, memory: 62, memoryIsShort: false)
    private let xcode = AppGroup.app("/Applications/Xcode.app")

    @Test func theTwoPartsOfTheLoadLeadToEachOther() {
        let use = AppUse(cores: [.init(group: xcode, amount: 1.8)], bytes: [.init(group: xcode, amount: 9.2 * Double(1 << 30))], names: [xcode: "Xcode"])
        let cpu = PanelList.load(.cpu, load, use: use), memory = PanelList.load(.memory, load, use: use)
        #expect(cpu.rows.first?.name == "Xcode" && cpu.rows.last?.opens == .load(.memory) && cpu.rows.last?.figure == "62")
        #expect(memory.rows.map(\.unit) == ["GB", nil] && memory.rows.last?.opens == .load(.cpu))
        // Not measured yet, and no memory figure: only what there is.
        #expect(PanelList.load(.cpu, LoadStatus(cpu: 38, memory: nil, memoryIsShort: false), use: nil).rows.isEmpty)
    }

    @Test func oneStepBackFromAProviderIsTheQuota() {
        #expect(PanelList.Kind.provider(.claude).back == .quota && PanelList.Kind.quota.back == nil && PanelList.Kind.load(.memory).back == nil)
    }

    @Test func eachProviderHasALineWithOrWithoutAReading() {
        let now = DesignReadings.now, board = QuotaBoard(readings: DesignReadings.readings().filter { $0.key != .codex }, now: now)
        let rows = PanelList.quota(board, now: now).rows
        #expect(rows.map(\.figure) == ["89", nil, "15"] && rows.map(\.tone) == [.strip, .strip, .alert])
        #expect(rows.map(\.opens) == [.provider(.claude), nil, .provider(.antigravity)])
        #expect(rows[1].spoken == "Codex，没有读数")
    }
}

struct BlockFaceTests {
    @Test func theLoadIsTheCPUUnlessOnlyTheMemoryIsShort() {
        func face(_ cpu: Int, _ memory: Int?, _ short: Bool) -> BlockFace { .load(LoadStatus(cpu: cpu, memory: memory, memoryIsShort: short), use: nil) }
        #expect(face(38, 92, false).opens == .load(.cpu) && face(38, 92, false).tone == .plain)
        #expect(face(38, 92, true).opens == .load(.memory) && face(38, 92, true).tone == .alert && face(38, 92, true).figure == .number("92"))
        #expect(face(95, 92, true).opens == .load(.cpu) && face(95, 92, true).tone == .alert)
    }

    @Test func notReadIsFaintAndOfflineIsTorn() {
        #expect(BlockFace.load(nil, use: nil).tone == .faint && BlockFace.network(nil).tone == .faint && BlockFace.network(nil).figure == .dash)
        #expect(BlockFace.network(.offline).tone == .alert && BlockFace.network(.offline).figure == .torn)
        let none = BlockFace.quota(QuotaBoard(readings: [:], now: DesignReadings.now), now: DesignReadings.now)
        #expect(none.tone == .faint && none.opens == nil && none.level == nil)
    }

    @Test func theQuotaIsTheOneThatNeedsWatchingMost() {
        let now = DesignReadings.now, face = BlockFace.quota(QuotaBoard(readings: DesignReadings.readings(), now: now), now: now)
        #expect(face.name == "Antigravity" && face.figure == .number("15") && face.tone == .alert && face.pace != nil)
        // An old reading never alarms.
        let old = BlockFace.quota(QuotaBoard(readings: DesignReadings.readings(at: now.addingTimeInterval(-3600)), now: now), now: now)
        #expect(old.tone == .faint)
    }
}
