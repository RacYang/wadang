import Foundation

/// The three things Wadang shows, in the order they stand in the menu bar item, left to right.
nonisolated enum Module: String, CaseIterable, Sendable {
    case quota, clock, battery

    var title: String {
        switch self {
        case .quota: "AI 额度"
        case .clock: "时钟"
        case .battery: "电池"
        }
    }
}

/// Which modules the menu bar item and the panel show, saved. At least one always stays.
nonisolated enum ModuleChoice {
    static let defaultsKey = "menuBarModules"

    static func isSaved(in defaults: UserDefaults) -> Bool { defaults.object(forKey: defaultsKey) != nil }

    /// The saved choice, left to right; all three when nothing (or nothing known) is saved.
    static func load(from defaults: UserDefaults) -> [Module] {
        let saved = Set((defaults.stringArray(forKey: defaultsKey) ?? []).compactMap(Module.init(rawValue:)))
        let chosen = Module.allCases.filter(saved.contains)
        return chosen.isEmpty ? Module.allCases : chosen
    }

    static func save(_ modules: [Module], to defaults: UserDefaults) {
        defaults.set(modules.map(\.rawValue), forKey: defaultsKey)
    }

    /// What is really shown of `chosen`: no battery on a Mac without one. With only the battery
    /// chosen there, the clock takes its place, so the item is never empty.
    static func shown(_ chosen: [Module], hasBattery: Bool) -> [Module] {
        let shown = chosen.filter { $0 != .battery || hasBattery }
        return shown.isEmpty ? [.clock] : shown
    }

    /// `chosen` with `module` added or taken away. Taking away the last one shown changes nothing.
    static func toggled(_ chosen: [Module], _ module: Module, hasBattery: Bool) -> [Module] {
        let shown = shown(chosen, hasBattery: hasBattery)
        if shown.contains(module) {
            guard shown.count > 1 else { return chosen }
            return chosen.filter { $0 != module }
        }
        // `shown` counts too: the clock standing in for a missing battery stays when another joins.
        return Module.allCases.filter { chosen.contains($0) || shown.contains($0) || $0 == module }
    }
}
