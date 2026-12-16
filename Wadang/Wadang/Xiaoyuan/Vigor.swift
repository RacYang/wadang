import Foundation

/// What the little one knows of the Mac: only what the app reads anyway, and only of what is turned on.
nonisolated struct MacState: Equatable, Sendable {
    /// In percent; nil with no reading.
    var cpu: Double?
    /// Megabytes a second.
    var download: Double?
    /// Percent; nil with no battery to mind.
    var charge: Double?
    var isPlugged = false
    /// The system charges the battery.
    var isCharging = false
    /// Losing charge on the charger.
    var isShortOfPower = false
    var quotaIsUsedUp = false
    /// What there is a fresh reading of.
    var known: Set<Block> = []

    /// Enough going on for it to say so when asked.
    var isBusy: Bool { (cpu ?? 0) >= 30 }
    /// Getting low, before the mark for it comes.
    var isTiring: Bool { !isPlugged && (charge ?? 100) < 20 }
}

/// How the little one is: the Mac's state as its own. Effort is its breath, weakness how full it is and
/// how open its eyes, and being lost where it looks. They lie over each other, from 0 to 1, with no
/// steps in between.
nonisolated struct Vigor: Equatable, Sendable {
    /// How hard it works: the CPU, or a download.
    var effort = 0.0
    /// The load is too much: it pants.
    var strain = 0.0
    /// The battery or the quota runs out.
    var weakness = 0.0
    /// No connection.
    var lost = 0.0
    /// A download is most of what it does.
    var download = 0.0

    /// From this CPU on it is at work; below it is calm.
    static let calmCPU = 14.0
    /// A download counts from here, in megabytes a second, and until it is below the second.
    static let downloadStarts = 1.0, downloadEnds = 0.5

    /// `about` leaves only one of the four: what it is being asked about.
    init(of mac: MacState, troubles: [Block], about: Set<Block> = Set(Block.allCases), isDownloading: Bool) {
        func has(_ block: Block) -> Bool { troubles.contains(block) && about.contains(block) }
        func share(_ value: Double) -> Double { min(1, max(0, value)) }
        let cpu = about.contains(.load) ? mac.cpu.map { share(($0 - Self.calmCPU) / 76) } ?? 0 : 0
        let load = isDownloading && about.contains(.network) ? 0.16 + 0.4 * share(log10(mac.download ?? 0) / 2) : 0
        effort = max(cpu, load)
        download = load > 0 && load >= effort * 0.9 ? 1 : 0
        strain = has(.load) ? 1 : 0
        lost = has(.network) ? 1 : 0
        let charge = mac.charge ?? 100
        if has(.battery) {
            weakness = mac.isShortOfPower ? 0.6 : mac.isCharging ? 0.5 : 0.8 + 0.2 * share((10 - charge) / 6)
        } else if about.contains(.battery), mac.isTiring {
            weakness = 0.5 * share((20 - charge) / 10)
        }
        if has(.quota) { weakness = max(weakness, mac.quotaIsUsedUp ? 0.8 : 0.42) }
    }

    init() {}

    /// Goes towards `goal`, each at its own pace.
    mutating func follow(_ goal: Vigor, for seconds: Double) {
        func approach(_ value: inout Double, _ goal: Double, _ pace: Double) { value += (goal - value) * (1 - exp(-seconds / pace)) }
        approach(&effort, goal.effort, 0.7)
        approach(&strain, goal.strain, 0.16)
        approach(&weakness, goal.weakness, 0.4)
        approach(&lost, goal.lost, 0.14)
        approach(&download, goal.download, 0.2)
    }

    /// Whether going there can wait for its next breath.
    func isClose(to goal: Vigor) -> Bool {
        abs(effort - goal.effort) < 0.05 && abs(weakness - goal.weakness) < 0.03 && strain == goal.strain && lost == goal.lost && download == goal.download
    }
}

/// One breath after the other: in, out, and a rest that is the first to go when there is more to do.
/// Under strain it pants four times and rests, over and over.
nonisolated struct Breath: Equatable, Sendable {
    private(set) var phase = 0.0
    private(set) var pant = 0.0
    /// How much larger it is for the air in it, of its size.
    private(set) var air = 0.0
    /// Begun anew in the middle of one, the air left of that goes out within a tenth of a second.
    private var left = 0.0, isAnew = false, wasSeen = false

    static let pants = 4.0, pantTime = 0.46
    /// The rest between, and once it has been seen.
    static let pantRest = 1.6, seenPantRest = 3.2

    static func period(_ vigor: Vigor) -> Double { 5.2 * pow(1.25 / 5.2, vigor.effort) * (1 + 0.25 * vigor.weakness) }
    /// It is at the pants, not at the rest after them.
    var isPanting: Bool { pant < Self.pants * Self.pantTime }

    mutating func startOver() { (phase, isAnew) = (0, true) }
    mutating func pantAnew() { (pant, isAnew) = (0, true) }

    mutating func step(_ seconds: Double, _ vigor: Vigor, isSeen: Bool) {
        let rest = 0.32 * (1 - min(1, vigor.effort * 2.5)), inhale = (1 - rest) * 0.44
        phase = (phase + seconds / Self.period(vigor)).truncatingRemainder(dividingBy: 1)
        let curve = Motion.Curve.inOut
        let slow = phase < inhale ? curve.at(phase / inhale) : phase < 1 - rest ? 1 - curve.at((phase - inhale) / (1 - rest - inhale)) : 0
        let gap = isSeen ? Self.seenPantRest : Self.pantRest, panting = Self.pants * Self.pantTime
        pant = vigor.strain > 0.02 ? (pant + seconds).truncatingRemainder(dividingBy: panting + gap) : 0
        let quick = isPanting ? (1 - cos(2 * .pi * pant / Self.pantTime)) / 2 : 0.38 * (1 - cos(2 * .pi * (pant - panting) / gap)) / 2
        func between(_ a: Double, _ b: Double, _ share: Double) -> Double { a + (b - a) * share }
        let own = between(slow, quick, vigor.strain) * between(between(0.075, 0.07, vigor.effort), 0.1, vigor.strain) * (1 - 0.5 * vigor.weakness) * (1 - vigor.lost)
        if isAnew || isSeen != wasSeen { (left, isAnew, wasSeen) = (air - own, false, isSeen) } else { left *= exp(-seconds / 0.04) }
        air = own + left
    }
}
