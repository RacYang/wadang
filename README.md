<p align="center"><img src="docs/images/icon.png" width="128" alt="Wadang app icon: a round tile end of paper tape with four scrolls"></p>

# Wadang 瓦当

English · [简体中文](README.zh-Hans.md)

A row of small, carefully drawn widgets for the macOS menu bar.

*Wadang* (瓦当) are the round carved tile ends that line the eaves of a traditional Chinese roof, one after another along the top edge. Wadang does the same along the top edge of your screen.

<p align="center">
  <img src="docs/images/battery.png" width="300" alt="Battery card: charge dial with supply and use watts">
  <img src="docs/images/clock.png" width="300" alt="Clock card: a 24-hour dial with the sun on its hand and the ticks as long as the sun is high">
  <img src="docs/images/quota.png" width="300" alt="AI quota card: one dial split per service, what is left of each as a figure">
</p>

## Widgets

**Battery** replaces the system battery icon and sits where it used to be. The icon, a capsule without an outline, shows not just the charge level but where it is heading: a short preview of the next half hour, with an arrow in or out. Click it for a dial with the charge level, time to full or empty, and how many watts the charger supplies and the Mac uses, each with its own pulse of current. Tap the watts used and the same ring turns into where the power goes: the apps using the most, each a run of the ring in proportion to its watts.

**Clock** adds a clock for any time zone. Click it for a 24-hour dial of that city's day: the sun on the hand, each tick as long as the sun is high at that hour, the moon in its actual phase, and where your local time falls on the same day.

**AI quota** shows what is left of your Claude Code, Codex and Antigravity plans, for whichever of them are installed and signed in on this Mac. In the menu bar it is a small open ring split per service, each part lit for what is left of its tightest quota; a service you are not signed in to stays faint. Click it for the same ring as a dial: per service a run of ticks with what is left as a figure, and a small mark where you would be if you spread the quota evenly until it refills; when you are using it faster than that, the part turns amber. Click a service to turn the dial into its own quotas.

More widgets will follow.

## Install

Download the latest `.dmg` from [Releases](https://github.com/RacYang/wadang/releases), open it and drag Wadang to Applications. The app is signed with Developer ID and notarized by Apple.

To replace the system battery icon, turn it off in System Settings › Control Center › Battery › Show in Menu Bar, then hold ⌘ and drag Wadang's icon where you want it. The AI quota item first appears at the left end of the menu bar icons; ⌘-drag it next to the clock and macOS keeps it there. Right-click any item to choose which items show (菜单栏显示) and, on the AI quota item, which services count (额度显示). "Open at Login" and "Check for Updates" (检查更新…) are in the menu that opens on right-click. When a newer version is out, that item turns into a download link for its dmg; open it and drag the new Wadang over the old one.

**Requirements:** macOS 26 or later. The interface is currently in Simplified Chinese only.

## Privacy

Wadang runs on your Mac and collects nothing. It goes online for two things. The update check: once a day, and when you choose "检查更新…", it asks the GitHub API for the latest release of this repository, with no account, identifier or usage data; the request carries only the app version and the usual browser-style headers. The AI quota: every five minutes, and when you open its card, it asks each service you are signed in to how much of your plan is left. For Codex and Antigravity it runs their own command-line tools (`codex app-server`, `agy usage`), which ask with their own sign-in. For Claude it reads Claude Code's sign-in token from your keychain and sends it only to Anthropic's usage endpoint (`api.anthropic.com/api/oauth/usage`); the token stays in memory and is never refreshed, stored or logged by Wadang. When the token has expired, Wadang runs `claude mcp list`, at most once an hour, so that Claude Code renews its own sign-in; that command uses no prompt and no quota, and also checks the MCP servers you have set up in Claude Code. It reads battery data from the system (IORegistry `AppleSmartBattery`) and, while the battery card is open, how much CPU energy each of your own processes has used (`proc_pid_rusage`), to show which apps the power goes to; these figures, like the quota figures, stay on your Mac and are not stored. It stores only your chosen time zone, menu bar positions and the last update check. It does not run in the App Sandbox, because the sandbox does not let an app read other processes' energy use.

## Build from source

Open `Wadang/Wadang.xcodeproj` in Xcode 26 and run the `Wadang` scheme. Unit tests are in `WadangTests`. There are no third-party dependencies.

`tools/render-*.sh` renders every icon state, the battery card, the clock card and the AI quota card off screen into `build/render/`, which is handy for checking a visual change.

The battery figures come from private IORegistry keys. A macOS update may rename or remove them; Wadang then falls back to showing only the charge level.

## License

[MIT](LICENSE) © 2026 RaCoo Yang
