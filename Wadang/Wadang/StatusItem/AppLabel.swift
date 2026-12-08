import AppKit
import UniformTypeIdentifiers

/// An app's name and icon as Finder shows them, looked up once per app while the app runs.
@MainActor
enum AppLabel {
    private static var cache: [AppGroup: (name: String, icon: NSImage)] = [:]

    static func name(_ group: AppGroup) -> String { lookup(group).name }
    static func icon(_ group: AppGroup) -> NSImage { lookup(group).icon }

    private static func lookup(_ group: AppGroup) -> (name: String, icon: NSImage) {
        if let known = cache[group] { return known }
        let found: (String, NSImage)
        switch group {
        case .app(let path):
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            found = (name, NSWorkspace.shared.icon(forFile: path))
        case .tool(let name):
            found = (name, NSWorkspace.shared.icon(for: .unixExecutable))
        case .system:
            found = ("屏幕与系统", NSImage())
        }
        cache[group] = found
        return found
    }
}
