import Foundation
import IOKit

/// Reads AppleSmartBattery from the IORegistry. Only property reads; no user client is opened.
nonisolated enum BatteryReader {
    static func read() -> BatteryReading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var props: [String: Any] = [:]
        for key in BatteryReading.registryKeys {
            if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() {
                props[key] = value
            }
        }
        return BatteryReading.parse(props)
    }
}
