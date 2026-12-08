# Wadang

A macOS menu bar app with small widgets: a battery item that replaces the system one, and a time-zone clock. Canonical name `wadang`, bundle id `app.racoo.Wadang`, display name "Wadang" (瓦当 on Chinese systems via `Wadang/Wadang/InfoPlist.xcstrings`).

## Architecture

- AppKit `NSStatusItem` shell (`StatusItem/StatusItemController.swift`); cards are SwiftUI `Canvas` views inside a `TimelineView`, shown in a borderless panel (`Card.swift`). Animation stops while a card is hidden or Reduce Motion is on.
- macOS 26 minimum, `LSUIElement` (no Dock icon), App Sandbox and Hardened Runtime on, the only extra entitlement is outgoing network for the update check, no third-party dependencies. Launch at login uses `SMAppService`.
- Each status item sets an `autosaveName` so macOS remembers its position. The battery item belongs where the system battery icon was.
- No numbers in the menu bar except the clock's time. Exact figures live in the cards.

## Data

- Battery: IORegistry `AppleSmartBattery` (`PowerTelemetryData`, `BatteryData`) in `Battery/BatteryReader.swift`. These keys are private and may change with any macOS update: when a value is missing, fall back to the charge level alone; never crash or show a wrong number. Discharge power is a wrapped 64-bit unsigned value; read it as `Int64`.
- Sampled every 2 s, power averaged over 10 s (`PowerAverager`). The menu bar icon redraws only when its shape changes.
- Updates (`Update/`): once a day (last success stored under `updateLastCheck`, `NSBackgroundActivityScheduler` wakes about hourly to see whether it is due) and from the menu, ask `api.github.com/repos/RacYang/wadang/releases/latest` (60 unauthenticated requests an hour per IP; drafts and pre-releases never come back). A newer release only changes the right-click menu item to "下载 x.y.z…" with a badge; the menu bar icons never change. The sandboxed app cannot replace itself, so the item opens the release's dmg in the browser. Releases must keep tags `v<MARKETING_VERSION>` and attach the `.dmg`.
- Clock: sun position from the NOAA low-precision formulas (`Clock/Sun.swift`), moon from the Astronomical Almanac low-precision series (`Clock/Moon.swift`), city coordinates from the system tz database (`/usr/share/zoneinfo/zone.tab`, links resolved via `tzdata.zi`). The chosen zone is stored under `clockTimeZone`; an unknown or missing id means follow the system.

## Code and tests

- Parsing, smoothing, state, rhythm and astronomy live in types that do not import AppKit, covered by `WadangTests` (Swift Testing). Run them before every commit.
- `tools/render-{icons,panel,clock}.sh` render every state off screen into `build/render/`. Use them to check any visual change before and after.
- UI strings are Simplified Chinese and hard-coded for now.
- The app icon is `Wadang/Wadang/AppIcon.icon` (Icon Composer). Glass, specular, shadow and translucency are off; layers swap per appearance with `hidden-specializations`. Its layer PNGs are generated outside this repo: regenerate them, do not edit by hand. `docs/images/icon.png` is its `ictool` Default export at 256 px.

## Release

- Developer ID signing with team `T2S6NAY7K4` (certificate is cloud-managed by Xcode), notarized, distributed as a dmg on GitHub Releases. Not on the Mac App Store.
- `scripts/release.sh submit` archives, signs and sends the build to the notary service. When notarization succeeds, `scripts/release.sh finish` exports the stapled app and builds `build/release/Wadang-<version>.dmg`.
- Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `Wadang/Wadang.xcodeproj/project.xcproj` for each release.
