import Foundation

/// How hard the Mac is working, in whole percent: the CPU over the last ten seconds and the memory
/// pressure now.
nonisolated struct LoadStatus: Equatable, Sendable {
    enum Part: Equatable, Sendable { case cpu, memory }

    /// The CPU is nearly all in use from here.
    static let highCPU = 90

    let cpu: Int
    /// The system's own pressure figure, not "memory used", which is always close to full on macOS;
    /// nil when it cannot be read.
    let memory: Int?
    /// The system itself says memory is short.
    let memoryIsShort: Bool

    var cpuIsHigh: Bool { cpu >= Self.highCPU }

    /// The one that stands for both where there is room for one: what wants a look, else the higher.
    var tighter: Part {
        guard let memory else { return .cpu }
        if cpuIsHigh != memoryIsShort { return cpuIsHigh ? .cpu : .memory }
        return memory > cpu ? .memory : .cpu
    }

    func percent(_ part: Part) -> Int { part == .memory ? memory ?? 0 : cpu }
    func needsAttention(_ part: Part) -> Bool { part == .memory ? memoryIsShort : cpuIsHigh }
}

/// The share of CPU time in use over a sliding window, from the kernel's cumulative ticks.
nonisolated struct CPUMeter: Sendable {
    /// Ticks since the Mac started, all cores together; 32-bit, so they run over after some weeks.
    struct Ticks: Equatable, Sendable {
        var busy: UInt32
        var idle: UInt32
    }

    private var window: SlidingWindow<(busy: Double, idle: Double)>
    private var last: Ticks?

    init(window: TimeInterval = 10) {
        self.window = SlidingWindow(length: window)
    }

    mutating func add(_ ticks: Ticks, at time: TimeInterval) {
        let sum = window.last?.value ?? (busy: 0, idle: 0)
        let more = last.map { (Double(ticks.busy &- $0.busy), Double(ticks.idle &- $0.idle)) } ?? (0, 0)
        window.add((sum.busy + more.0, sum.idle + more.1), at: time)
        last = ticks
    }

    /// 0 to 1; nil until two readings apart.
    var share: Double? {
        guard let first = window.first?.value, let last = window.last?.value else { return nil }
        let busy = last.busy - first.busy, all = busy + last.idle - first.idle
        return all > 0 ? busy / all : nil
    }
}

/// Readings of a running total, kept for as long as the window needs: from the newest one at least
/// a window old.
nonisolated struct SlidingWindow<Value: Sendable>: Sendable {
    let length: TimeInterval
    private var readings: [(time: TimeInterval, value: Value)] = []

    init(length: TimeInterval) { self.length = length }

    var first: (time: TimeInterval, value: Value)? { readings.first }
    var last: (time: TimeInterval, value: Value)? { readings.last }

    mutating func add(_ value: Value, at time: TimeInterval) {
        readings.append((time, value))
        while readings.count > 2, time - readings[1].time >= length { readings.removeFirst() }
    }
}

nonisolated enum LoadText {
    static func accessibility(_ status: LoadStatus?) -> String {
        guard let status else { return "负载" }
        let memory = status.memory.map { "内存压力 \($0)%" + (status.memoryIsShort ? "，内存不足" : "") }
        return ["负载：CPU \(status.cpu)%", memory].compactMap { $0 }.joined(separator: "，")
    }
}
