import Darwin
import Foundation

/// Reads every process's cumulative CPU energy or CPU time with `proc_pid_rusage` (public, no root).
/// Only the user's own processes can be read; root processes (WindowServer, kernel_task, system
/// daemons) fail and are skipped, so their use stays in the rest of the Mac's. Needs the app outside
/// the App Sandbox, which refuses `proc_pid_rusage` on any other process.
nonisolated enum ProcessUseReader {
    enum Measure: Sendable {
        /// Nanojoules the CPU spent; zero where the hardware does not report it.
        case energy
        /// Nanoseconds on the CPU, all cores together.
        case cpuTime
    }

    /// What each readable process has used since it started.
    static func counts(_ measure: Measure) -> [ProcessKey: UInt64] {
        var result: [ProcessKey: UInt64] = [:]
        for pid in pids() {
            var info = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                }
            }
            guard status == 0 else { continue }
            result[ProcessKey(pid: pid, start: info.ri_proc_start_abstime)] = switch measure {
            case .energy: info.ri_energy_nj
            case .cpuTime: nanoseconds(info.ri_user_time &+ info.ri_system_time)
            }
        }
        return result
    }

    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var base = mach_timebase_info()
        guard mach_timebase_info(&base) == KERN_SUCCESS, base.denom > 0 else { return (1, 1) }
        return (UInt64(base.numer), UInt64(base.denom))
    }()

    /// CPU times come in the machine's own clock ticks (41.7 ns on Apple silicon).
    private static func nanoseconds(_ ticks: UInt64) -> UInt64 {
        let whole = ticks / timebase.denom, part = ticks % timebase.denom
        return whole &* timebase.numer &+ part &* timebase.numer / timebase.denom
    }

    /// Parent and executable path, or nil when the process has gone or cannot be read.
    static func facts(of pid: Int32) -> ProcessFacts? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        let path = length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : ""
        return ProcessFacts(parent: Int32(bsd.pbi_ppid), path: path)
    }

    private static func pids() -> [Int32] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Room for processes that start between the two calls.
        var pids = [Int32](repeating: 0, count: Int(count) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size))
        guard filled > 0 else { return [] }
        return pids.prefix(Int(filled)).filter { $0 > 0 }
    }
}
