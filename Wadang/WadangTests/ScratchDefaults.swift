import Foundation

/// Settings for one test, kept in memory. A real suite leaves a file behind in
/// `~/Library/Preferences`: the preferences daemon writes it after the test has removed it.
final class ScratchDefaults {
    let defaults: UserDefaults = InMemory()

    private final class InMemory: UserDefaults {
        private var values: [String: Any] = [:]

        init() { super.init(suiteName: nil)! }

        override func object(forKey key: String) -> Any? { values[key] }
        override func set(_ value: Any?, forKey key: String) { values[key] = value }
        override func set(_ value: Bool, forKey key: String) { values[key] = value }
        override func removeObject(forKey key: String) { values[key] = nil }
        override func string(forKey key: String) -> String? { values[key] as? String }
        override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
        override func data(forKey key: String) -> Data? { values[key] as? Data }
        override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    }
}
