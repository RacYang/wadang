import Foundation

/// A throwaway defaults domain. The app runs outside the sandbox, so a test domain would land in
/// the user's own `~/Library/Preferences`; this one is deleted when the test is done with it.
final class ScratchDefaults {
    let name = "WadangTests-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: name)!
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Preferences/\(name).plist")
        try? FileManager.default.removeItem(at: file)
    }
}
