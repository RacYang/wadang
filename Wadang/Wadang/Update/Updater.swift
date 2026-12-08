import AppKit
import Foundation

/// Checks GitHub once a day for a newer release, and on demand from the menu. A newer release
/// shows up only in the menu ("下载 x.y.z…" with a badge); the menu bar icons do not change.
/// The app cannot replace itself inside the sandbox, so "download" hands the dmg to the browser.
@MainActor
@Observable
final class Updater {
    static let feed = URL(string: "https://api.github.com/repos/RacYang/wadang/releases/latest")!

    /// A newer release than this build, kept until the user installs it or a check finds a newer one.
    private(set) var available: Release?
    private(set) var isChecking = false

    private let defaults: UserDefaults
    private let current: AppVersion
    private var scheduler: NSBackgroundActivityScheduler?
    /// The check in flight; a second caller waits for it instead of starting another.
    private var running: Task<Bool, Never>?

    private static let lastCheckKey = "updateLastCheck"
    private static let availableKey = "updateAvailable"

    init(defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        self.defaults = defaults
        current = AppVersion(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? AppVersion("0")!
        if let data = defaults.data(forKey: Self.availableKey),
           let stored = try? JSONDecoder().decode(Release.self, from: data) {
            setAvailable(stored.isNewer(than: current) ? stored : nil)
        }
    }

    /// Checks now if a day has passed, then wakes about hourly to see whether it is due again.
    /// The last check is stored, so quitting or sleeping does not reset the day.
    func start() {
        Task { await checkIfDue() }
        let scheduler = NSBackgroundActivityScheduler(identifier: "app.racoo.Wadang.updateCheck")
        scheduler.repeats = true
        scheduler.interval = 60 * 60
        scheduler.tolerance = 10 * 60
        scheduler.qualityOfService = .utility
        scheduler.schedule { [weak self] completion in
            Task { @MainActor in
                await self?.checkIfDue()
                completion(.finished)
            }
        }
        self.scheduler = scheduler
    }

    private func checkIfDue() async {
        let last = defaults.object(forKey: Self.lastCheckKey) as? Date
        guard UpdateSchedule.isDue(lastCheck: last, now: .now) else { return }
        await check()
    }

    /// `false` when the check failed; a failed check is not recorded, so the next wake tries again.
    @discardableResult
    private func check() async -> Bool {
        if let running { return await running.value }
        let task = Task { await fetch() }
        running = task
        isChecking = true
        let succeeded = await task.value
        running = nil
        isChecking = false
        return succeeded
    }

    private func fetch() async -> Bool {
        var request = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Wadang/\(current)", forHTTPHeaderField: "User-Agent")
        let latest: Release?
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                // A tag that does not read as a version is no release to offer; counting the check
                // as done keeps it from retrying every hour.
                latest = Release.parse(gitHub: data)
            case 404:
                latest = nil   // No published release yet.
            default:
                return false
            }
        } catch {
            return false
        }
        defaults.set(Date.now, forKey: Self.lastCheckKey)
        setAvailable(latest.flatMap { $0.isNewer(than: current) ? $0 : nil })
        return true
    }

    private func setAvailable(_ release: Release?) {
        available = release
        if let release, let data = try? JSONEncoder().encode(release) {
            defaults.set(data, forKey: Self.availableKey)
        } else {
            defaults.removeObject(forKey: Self.availableKey)
        }
    }

    /// The menu's "检查更新…": checks at once (or joins a check already running) and always answers
    /// with an alert.
    func checkNow() {
        Task {
            let succeeded = await check()
            let offer = succeeded ? available : nil
            let alert = NSAlert()
            if !succeeded {
                alert.messageText = "无法检查更新"
                alert.informativeText = "稍后再试。"
                alert.addButton(withTitle: "好")
            } else if let offer {
                alert.messageText = "瓦当 \(offer.version) 可以下载"
                alert.informativeText = "你现在用的是 \(current)。"
                alert.addButton(withTitle: "下载")
                alert.addButton(withTitle: "以后")
            } else {
                alert.messageText = "瓦当 \(current) 已是最新版本"
                alert.addButton(withTitle: "好")
            }
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn, let offer {
                download(offer)
            }
        }
    }

    func download(_ release: Release) {
        NSWorkspace.shared.open(release.safeDownload)
    }
}
