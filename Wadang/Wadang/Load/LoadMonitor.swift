import Darwin
import Foundation
import Observation

/// The kernel's public figures: CPU ticks and memory pressure. No privileges needed.
nonisolated enum LoadReader {
    /// Asking for the port each time would take a new reference each time.
    private static let host = mach_host_self()

    static func ticks() -> CPUMeter.Ticks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        // User, system, idle, nice.
        let t = info.cpu_ticks
        return CPUMeter.Ticks(busy: t.0 &+ t.1 &+ t.3, idle: t.2)
    }

    /// How much of the memory the system can no longer easily free, in percent.
    static func memoryPressure() -> Int? {
        integer("kern.memorystatus_level").flatMap { (0...100).contains($0) ? 100 - $0 : nil }
    }

    /// The system's own verdict: 1 normal, 2 warning, 4 critical.
    static func memoryIsShort() -> Bool { (integer("kern.memorystatus_vm_pressure_level") ?? 1) >= 2 }

    private static func integer(_ name: String) -> Int? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }
}

/// Reads the load every two seconds while it is shown.
@MainActor
@Observable
final class LoadMonitor {
    /// Nil until the first two readings, and when the system gives none.
    private(set) var status: LoadStatus?

    @ObservationIgnored private var meter = CPUMeter()
    @ObservationIgnored private var timer: Timer?

    var isActive: Bool {
        get { timer != nil }
        set {
            guard newValue != isActive else { return }
            timer?.invalidate()
            timer = nil
            (meter, status) = (CPUMeter(), nil)
            if newValue {
                sample()
                timer = .sampling { [weak self] in self?.sample() }
            }
        }
    }

    private func sample() {
        if let ticks = LoadReader.ticks() { meter.add(ticks, at: ProcessInfo.processInfo.systemUptime) } else { meter = CPUMeter() }
        let next = meter.share.map {
            LoadStatus(cpu: Int(($0 * 100).rounded()), memory: LoadReader.memoryPressure(), memoryIsShort: LoadReader.memoryIsShort())
        }
        if next != status { status = next }
    }
}

extension Timer {
    /// Every `interval` seconds, the first time after one, so a figure that needs two readings comes soon.
    /// In the common modes, so it goes on while a menu is open.
    @MainActor
    static func sampling(every interval: TimeInterval = 2, _ body: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(fire: Date(timeIntervalSinceNow: 1), interval: interval, repeats: true) { _ in MainActor.assumeIsolated { body() } }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
