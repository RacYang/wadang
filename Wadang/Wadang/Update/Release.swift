import Foundation

/// A version number such as `1.0.2`, read from a tag (`v1.0.2`) or the bundle version. Compared
/// component by component as integers, a missing component counting as 0, so `1.0` equals `1.0.0`.
nonisolated struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    let components: [Int]

    init?(_ text: String) {
        var text = Substring(text.trimmingCharacters(in: .whitespaces))
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        var components: [Int] = []
        for piece in text.split(separator: ".", omittingEmptySubsequences: false) {
            guard let number = Int(piece), number >= 0 else { return nil }
            components.append(number)
        }
        guard !components.isEmpty else { return nil }
        self.components = components
    }

    var description: String { components.map(String.init).joined(separator: ".") }

    private static func padded(_ a: AppVersion, _ b: AppVersion) -> ([Int], [Int]) {
        let count = max(a.components.count, b.components.count)
        return (a.components + Array(repeating: 0, count: count - a.components.count),
                b.components + Array(repeating: 0, count: count - b.components.count))
    }

    static func == (a: AppVersion, b: AppVersion) -> Bool {
        let (x, y) = padded(a, b)
        return x == y
    }

    static func < (a: AppVersion, b: AppVersion) -> Bool {
        let (x, y) = padded(a, b)
        return x.lexicographicallyPrecedes(y)
    }
}

/// The newest published release: its version and where to download it.
nonisolated struct Release: Equatable, Codable, Sendable {
    static let releasesPage = URL(string: "https://github.com/RacYang/wadang/releases")!

    /// Display form, without the tag's `v` (`1.0.2`).
    var version: String
    /// The dmg attached to the release, or the release page when it has none.
    var download: URL

    var appVersion: AppVersion? { AppVersion(version) }

    /// Only https links on github.com (asset downloads redirect from there) are opened; anything
    /// else, from the network or from stored defaults, falls back to the releases page.
    static func isTrusted(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".github.com")
    }

    var safeDownload: URL { Self.isTrusted(download) ? download : Self.releasesPage }

    func isNewer(than current: AppVersion) -> Bool {
        guard let mine = appVersion else { return false }
        return mine > current
    }

    /// Reads GitHub's `GET /repos/{owner}/{repo}/releases/latest` response. Drafts and pre-releases
    /// never come from that endpoint; they are skipped here too in case one does.
    static func parse(gitHub data: Data) -> Release? {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        struct Payload: Decodable {
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
            let assets: [Asset]?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.draft != true, payload.prerelease != true,
              let version = AppVersion(payload.tag_name) else { return nil }
        let dmg = payload.assets?.first { $0.name.lowercased().hasSuffix(".dmg") && isTrusted($0.browser_download_url) }
        let page = isTrusted(payload.html_url) ? payload.html_url : releasesPage
        return Release(version: version.description, download: dmg?.browser_download_url ?? page)
    }
}

/// When the automatic check is due: once a day after the last successful check.
nonisolated enum UpdateSchedule {
    static let interval: TimeInterval = 24 * 60 * 60

    /// Due when there has been no successful check, a day has passed, or the clock went back
    /// behind the last check.
    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval || now < lastCheck
    }
}
