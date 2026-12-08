import Foundation

/// Up to 1.0.x Wadang ran in the App Sandbox, so its settings (the chosen time zone, the last
/// update check) live in its container. Outside the sandbox it reads `~/Library/Preferences`, so
/// they are copied over once, before anything reads them. A key already set here is kept.
nonisolated enum SandboxMigration {
    static let doneKey = "sandboxSettingsMigrated"

    static func containerPreferences(bundleID: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(bundleID)/Data/Library/Preferences/\(bundleID).plist")
    }

    /// Runs once. With no container (a fresh install) there is nothing to copy; a container that
    /// exists but cannot be read is tried again on the next launch rather than given up on.
    static func run(defaults: UserDefaults, source: URL) {
        guard !defaults.bool(forKey: doneKey) else { return }
        do {
            let data = try Data(contentsOf: source)
            let old = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        } catch CocoaError.fileReadNoSuchFile {
            // Never sandboxed on this Mac.
        } catch {
            return
        }
        defaults.set(true, forKey: doneKey)
    }
}
