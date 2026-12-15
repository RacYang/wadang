import Foundation

/// The things Wadang shows, in the order they stand in the menu bar item and the panel, left to
/// right: the world outside (what is left of the quota, the network) before the clock, this Mac
/// (its load, what is left in the battery) after it.
nonisolated enum Module: String, CaseIterable, Sendable {
    case quota, network, clock, load, battery

    var title: String {
        switch self {
        case .quota: "AI 额度"
        case .network: "网络"
        case .clock: "时钟"
        case .load: "负载"
        case .battery: "电池"
        }
    }
}

/// Which modules the menu bar item and the panel show, saved. At least one always stays.
nonisolated enum ModuleChoice {
    static let defaultsKey = "menuBarModules"
    /// The modules there were when the choice was saved. One that came later was never turned off,
    /// so it shows.
    static let knownKey = "menuBarModulesKnown"
    /// What a choice saved without that list was made from (1.0.6 and before).
    static let firstKnown: [Module] = [.quota, .clock, .battery]

    static func isSaved(in defaults: UserDefaults) -> Bool { defaults.object(forKey: defaultsKey) != nil }

    /// The saved choice and the modules newer than it, left to right; all of them when nothing (or
    /// nothing known) is saved.
    static func load(from defaults: UserDefaults) -> [Module] {
        func modules(_ key: String) -> [Module]? { defaults.stringArray(forKey: key)?.compactMap(Module.init(rawValue:)) }
        guard let saved = modules(defaultsKey), !saved.isEmpty else { return Module.allCases }
        let known = modules(knownKey) ?? firstKnown
        return Module.allCases.filter { saved.contains($0) || !known.contains($0) }
    }

    static func save(_ modules: [Module], to defaults: UserDefaults) {
        defaults.set(modules.map(\.rawValue), forKey: defaultsKey)
        defaults.set(Module.allCases.map(\.rawValue), forKey: knownKey)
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
