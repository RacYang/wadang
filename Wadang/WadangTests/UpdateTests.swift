import Foundation
import Testing
@testable import Wadang

struct AppVersionTests {
    @Test func readsTagsAndBundleVersions() {
        #expect(AppVersion("v1.0.2")?.components == [1, 0, 2])
        #expect(AppVersion("1.0.1")?.components == [1, 0, 1])
        #expect(AppVersion("V2")?.description == "2")
        #expect(AppVersion("") == nil)
        #expect(AppVersion("v1.0-beta") == nil)
        #expect(AppVersion("1..2") == nil)
    }

    @Test func comparesComponentsAsNumbers() {
        #expect(AppVersion("1.0.10")! > AppVersion("1.0.9")!)
        #expect(AppVersion("1.1")! > AppVersion("1.0.9")!)
        #expect(AppVersion("v1.0")! == AppVersion("1.0.0")!)
        #expect(!(AppVersion("1.0")! < AppVersion("1.0.0")!))
        #expect(AppVersion("1.0.1")! < AppVersion("v1.0.2")!)
    }
}

struct ReleaseTests {
    private func payload(tag: String, assets: [String], prerelease: Bool = false) -> Data {
        let list = assets.map { #"{"name":"\#($0)","browser_download_url":"https://github.com/RacYang/wadang/releases/download/\#(tag)/\#($0)"}"# }
        return Data(#"""
        {"tag_name":"\#(tag)","html_url":"https://github.com/RacYang/wadang/releases/tag/\#(tag)",
         "draft":false,"prerelease":\#(prerelease),"assets":[\#(list.joined(separator: ","))]}
        """#.utf8)
    }

    @Test func picksTheDmg() {
        let release = Release.parse(gitHub: payload(tag: "v1.0.2", assets: ["notes.txt", "Wadang-1.0.2.dmg"]))
        #expect(release?.version == "1.0.2")
        #expect(release?.download.absoluteString == "https://github.com/RacYang/wadang/releases/download/v1.0.2/Wadang-1.0.2.dmg")
    }

    @Test func fallsBackToTheReleasePage() {
        let release = Release.parse(gitHub: payload(tag: "v1.0.2", assets: []))
        #expect(release?.download.absoluteString == "https://github.com/RacYang/wadang/releases/tag/v1.0.2")
    }

    @Test func skipsPreReleasesAndBadTags() {
        #expect(Release.parse(gitHub: payload(tag: "v1.1.0", assets: [], prerelease: true)) == nil)
        #expect(Release.parse(gitHub: payload(tag: "nightly", assets: [])) == nil)
        #expect(Release.parse(gitHub: Data("not json".utf8)) == nil)
    }

    @Test func opensOnlyGitHubHTTPSLinks() {
        #expect(Release.isTrusted(URL(string: "https://github.com/RacYang/wadang/releases/download/v1.0.2/Wadang-1.0.2.dmg")!))
        #expect(!Release.isTrusted(URL(string: "http://github.com/RacYang/wadang/releases")!))
        #expect(!Release.isTrusted(URL(string: "file:///Applications/Calculator.app")!))
        #expect(!Release.isTrusted(URL(string: "https://github.com.example.net/x.dmg")!))
        let stored = Release(version: "1.0.2", download: URL(string: "file:///tmp/x.dmg")!)
        #expect(stored.safeDownload == Release.releasesPage)
    }

    @Test func newerOnlyWhenTheVersionIsHigher() {
        let release = Release(version: "1.0.2", download: URL(string: "https://example.com")!)
        #expect(release.isNewer(than: AppVersion("1.0.1")!))
        #expect(!release.isNewer(than: AppVersion("1.0.2")!))
        #expect(!release.isNewer(than: AppVersion("1.1")!))
    }
}

struct UpdateScheduleTests {
    private let now = Date(timeIntervalSince1970: 1_796_249_130)

    @Test func dueOncePerDay() {
        #expect(UpdateSchedule.isDue(lastCheck: nil, now: now))
        #expect(!UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
    }

    @Test func dueWhenTheClockWentBack() {
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }
}
