import Foundation

/// Wording for the panel and the accessibility label. Kept free of view code so it can be tested.
/// All state words are four characters so the label reads as one set.
nonisolated enum BatteryText {
    static func label(_ label: BatteryStatus.Label) -> String {
        switch label {
        case .lowBattery: "电量不足"
        case .insufficientPower: "供电不足"
        case .lowPowerMode: "省电模式"
        case .charged: "充电完成"
        case .slowCharging: "慢速充电"
        case .charging: "正在充电"
        case .chargingPaused: "暂停充电"
        }
    }

    /// "X 后充满" while charging, "X 后耗尽" while draining, otherwise `nil`. Short enough to sit
    /// between the dial's two ends at six o'clock.
    static func time(_ status: BatteryStatus) -> String? {
        guard let minutes = status.minutesRemaining else { return nil }
        switch status.flow {
        case .charging: return "\(duration(minutes))后充满"
        case .pluggedDraining, .onBattery: return "\(duration(minutes))后耗尽"
        case .pluggedIdle: return nil
        }
    }

    static func duration(_ minutes: Int) -> String {
        let m = max(1, minutes)
        if m < 60 { return "\(m) 分钟" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) 小时" : "\(h) 小时 \(r) 分"
    }

    static func accessibility(_ status: BatteryStatus) -> String {
        [
            "电池 \(status.percent)%",
            status.connected ? "接着电源" : "用电池",
            status.label.map(label),
            time(status),
        ].compactMap { $0 }.joined(separator: "，")
    }
}
