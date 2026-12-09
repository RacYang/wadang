# Wadang

A macOS menu bar app with small widgets: a battery item that replaces the system one, a time-zone clock, and an AI quota item (Claude Code, Codex, Antigravity). Canonical name `wadang`, bundle id `app.racoo.Wadang`, display name "Wadang" (瓦当 on Chinese systems via `Wadang/Wadang/InfoPlist.xcstrings`).

## Architecture

- AppKit `NSStatusItem` shell (`StatusItem/StatusItemController.swift`); cards are SwiftUI `Canvas` views inside a `TimelineView`, shown in a borderless panel (`Card.swift`). Animation stops while a card is hidden or Reduce Motion is on.
- macOS 26 minimum, `LSUIElement` (no Dock icon), Hardened Runtime on, no entitlements, no third-party dependencies. Launch at login uses `SMAppService`.
- Not sandboxed since the per-app power: the App Sandbox refuses `proc_pid_rusage` on any other process. Up to 1.0.x it was sandboxed, so `SandboxMigration` copies the old container's settings (`~/Library/Containers/app.racoo.Wadang/…/app.racoo.Wadang.plist`) into the normal domain once at launch, before anything reads them; a key already set is kept. The same team's signature reads its own container without a prompt.
- Each status item sets an `autosaveName` so macOS remembers its position. The battery item belongs where the system battery icon was. A new item appears at the left end of the status items and macOS ignores a seeded preferred position, so the user ⌘-drags the quota item next to the clock once.
- An item with nothing to show takes no width (`length = 0`); `isVisible` is left alone because macOS keeps it as the user's choice once they ⌘-drag an item off the bar.
- No numbers in the menu bar except the clock's time. Exact figures live in the cards.

## Data

- Battery: IORegistry `AppleSmartBattery` (`PowerTelemetryData`, `BatteryData`) in `Battery/BatteryReader.swift`. These keys are private and may change with any macOS update: when a value is missing, fall back to the charge level alone; never crash or show a wrong number. Discharge power is a wrapped 64-bit unsigned value; read it as `Int64`.
- Sampled every 2 s, power averaged over 10 s (`PowerAverager`). The menu bar icon redraws only when its shape changes.
- Per-app power (`Battery/AppEnergy.swift`, `ProcessEnergyReader.swift`, `AppPowerMonitor.swift`): each process's cumulative CPU energy `ri_energy_nj` from `proc_pid_rusage` (public, no root), differenced over a 10 s window. CPU only, and only the user's own processes: root processes, the screen, graphics and memory stay in "the rest" (the Mac's total minus the apps). A process counts for the outermost `.app` in its path, else its nearest ancestor inside an app (a command counts for Terminal), else it is system (in the rest) or a tool by name. Sampled off the main thread every 2 s only while the battery card is open. `UseRing` turns the dial's 60 ticks into the top three apps plus the screen and system, at the true scale of the Mac's total: apps' CPU is usually a few percent of it, so each app has at least one tick, and the system group never shows on its own.
- Updates (`Update/`): once a day (last success stored under `updateLastCheck`, `NSBackgroundActivityScheduler` wakes about hourly to see whether it is due) and from the menu, ask `api.github.com/repos/RacYang/wadang/releases/latest` (60 unauthenticated requests an hour per IP; drafts and pre-releases never come back). A newer release only changes the right-click menu item to "下载 x.y.z…" with a badge; the menu bar icons never change. The app does not install updates itself: the item opens the release's dmg in the browser. Releases must keep tags `v<MARKETING_VERSION>` and attach the `.dmg`.
- AI quota (`Quota/`, `StatusItem/Quota*.swift`): each provider shows only when installed and signed in. A GUI app's PATH lacks `~/.local/bin` and the like, so `ToolLocator` also looks in the usual directories.
  - Antigravity: `agy usage --json`, only with agy ≥ 1.5.27 (checked once per binary path and mtime), `AGY_CLI_DISABLE_AUTO_UPDATE=true`.
  - Codex: `codex app-server --listen stdio://`, JSON-RPC `initialize`, `initialized`, then `account/rateLimits/read`. Sign-in and refresh are the CLI's; never touch `~/.codex/auth.json`.
  - Claude: Claude Code's token from keychain item `Claude Code-credentials` via `/usr/bin/security` (no prompt for this app), then `GET api.anthropic.com/api/oauth/usage` with `anthropic-beta: oauth-2025-04-20` and UA `Wadang/<version>`. Read-only: never refresh the token (that rotates Claude Code's refresh token and can sign it out), never write, store or log it. An expired or refused token is not sent; the last reading stays and turns stale until Claude Code runs and puts a new token in the keychain. 429 waits for `Retry-After`, else 5 min doubling up to an hour. A keychain read that fails is not retried until relaunch, so a prompting keychain is not asked every few minutes.
  - Read every 5 min, at launch, on wake, and when the card opens if the last read is over a minute old. A failed read keeps the last reading; "not installed / signed out" removes it. A reading older than 15 min is stale (dimmed dots, "N 小时前更新"). Nothing is stored.
  - The glyph is 3×5 dots, one row per provider, lit for its tightest window. The card's lead figure is the window with the lowest standing (what is left minus the time left; an empty window first). Lines that don't fit fold: full sub-quotas first, then those that least need watching.
- Clock: sun position from the NOAA low-precision formulas (`Clock/Sun.swift`), moon from the Astronomical Almanac low-precision series (`Clock/Moon.swift`), city coordinates from the system tz database (`/usr/share/zoneinfo/zone.tab`, links resolved via `tzdata.zi`). The chosen zone is stored under `clockTimeZone`; an unknown or missing id means follow the system.

## Code and tests

- Parsing, smoothing, state, rhythm and astronomy live in types that do not import AppKit, covered by `WadangTests` (Swift Testing). Run them before every commit. The test host is the unsandboxed app, so a test's defaults domain lands in the real `~/Library/Preferences`: use `ScratchDefaults`, which deletes it.
- `tools/render-{icons,panel,clock,quota}.sh` render every state off screen into `build/render/`. Use them to check any visual change before and after.
- UI strings are Simplified Chinese and hard-coded for now.
- The app icon is `Wadang/Wadang/AppIcon.icon` (Icon Composer). Glass, specular, shadow and translucency are off; layers swap per appearance with `hidden-specializations`. Its layer PNGs are generated outside this repo: regenerate them, do not edit by hand. `docs/images/icon.png` is its `ictool` Default export at 256 px.

## Release

- Developer ID signing with team `T2S6NAY7K4` (certificate is cloud-managed by Xcode), notarized, distributed as a dmg on GitHub Releases. Not on the Mac App Store.
- `scripts/release.sh submit` archives, signs and sends the build to the notary service. When notarization succeeds, `scripts/release.sh finish` exports the stapled app and builds `build/release/Wadang-<version>.dmg`.
- Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `Wadang/Wadang.xcodeproj/project.xcproj` for each release.
