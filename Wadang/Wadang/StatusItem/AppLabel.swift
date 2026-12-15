import AppKit

/// An app's name as Finder shows it, or the app's own short name where that is shorter ("Chrome"
/// for "Google Chrome"), looked up once per app while the app runs.
@MainActor
enum AppLabel {
    private static var cache: [AppGroup: String] = [:]

    static func name(_ group: AppGroup) -> String {
        if let known = cache[group] { return known }
        let found = lookup(group)
        cache[group] = found
        return found
    }

    private static func lookup(_ group: AppGroup) -> String {
        switch group {
        case .app(let path):
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            let bundle = Bundle(path: path)
            let short = (bundle?.localizedInfoDictionary?["CFBundleName"] ?? bundle?.infoDictionary?["CFBundleName"]) as? String
            return short.map { !$0.isEmpty && $0.count < name.count ? $0 : name } ?? name
        case .tool(let name): return name
        case .system: return UseScale.restName
        }
    }
}
