<p align="center"><img src="docs/images/icon.png" width="128" alt="Wadang app icon: a round tile end of paper tape with four scrolls"></p>

# Wadang 瓦当

English · [简体中文](README.zh-Hans.md)

A row of small, carefully drawn widgets for the macOS menu bar.

*Wadang* (瓦当) are the round carved tile ends that line the eaves of a traditional Chinese roof, one after another along the top edge. Wadang does the same along the top edge of your screen.

<p align="center">
  <img src="docs/images/clock.png" width="612" alt="The panel: five round gauges, the clock in the middle, the AI quota and the network on its left, the load and the battery on its right">
</p>
<p align="center">
  <img src="docs/images/battery.png" width="400" alt="The battery in the middle: charge, time to full, watts supplied and used">
  <img src="docs/images/quota.png" width="400" alt="The AI quota in the middle, in dark mode: one scale split per service, what is left of each as a figure">
</p>
<p align="center">
  <img src="docs/images/load.png" width="400" alt="The load in the middle: a hand at the CPU in use, the ticks lit to the memory pressure">
  <img src="docs/images/network.png" width="400" alt="The network in the middle, in dark mode: a hand at the speed down, the ticks lit to the speed up">
</p>

## Widgets

The five share one menu bar item and one panel, a circle each, in the same order. Click the item to open the panel; click a circle at the side to bring it to the middle. Orange means one thing: look here first.

**Battery** replaces the system battery icon and sits where it used to be. Its rays show the charge, and those that will change in the next half hour stand apart; plugged in, the battery in the middle turns into a plug. On the panel it adds the time to full or empty and a loop of current with the watts the charger supplies and the Mac uses, the lines as thick as the watts. Click the watts used and the scale turns into where the power goes: the apps using the most, each a run in proportion to its watts.

**Load** tells how hard the Mac is working. The hand points at the CPU in use and the ticks light up to the memory pressure, the system's own measure of how short memory is. Click "CPU" to see which apps are using it.

**Network** tells whether you are connected and how fast. On a scale from 10 KB/s to 1 GB/s the hand points at the speed down and the ticks light up to the speed up; at the bottom is how you are connected, Wi-Fi with its signal or a cable, under an arch when it goes through a VPN or a proxy.

**Clock** adds a clock for any time zone. On the panel it is a 24-hour dial of that city's day: noon at the top, a band for the night, the moon in its actual phase, and a small mark for your local time. Click the city to pick another.

**AI quota** shows what is left of your Claude Code, Codex and Antigravity plans, for whichever of them are installed and signed in on this Mac. In the middle of the panel the scale is split per service, each part lit for what is left of its tightest quota; a service you are not signed in to stays faint. In the menu bar, and at a side, the service that is tightest stands for all. A small mark shows where you would be if you spread the quota evenly until it refills; when you are using it faster than that, the part turns orange. Click a service's figure to see its own quotas.

More widgets will follow.

## Install

Download the latest `.dmg` from [Releases](https://github.com/RacYang/wadang/releases), open it and drag Wadang to Applications. The app is signed with Developer ID and notarized by Apple.

To replace the system battery icon, turn it off in System Settings › Control Center › Battery › Show in Menu Bar, then hold ⌘ and drag Wadang's icon where you want it; macOS keeps it there. The network widget shows the Wi-Fi signal too, so you can also turn the system's Wi-Fi icon off there (Wi-Fi › Show in Menu Bar). Right-click Wadang's icon to choose which widgets show (菜单栏显示) and which services count (额度显示). "Open at Login" and "Check for Updates" (检查更新…) are in the same menu. When a newer version is out, that item turns into a download link for its dmg; open it and drag the new Wadang over the old one.

**Requirements:** macOS 26 or later. The interface is currently in Simplified Chinese only.

## Privacy

Wadang runs on your Mac and collects nothing. It goes online for two things. The update check: once a day, and when you choose "检查更新…", it asks the GitHub API for the latest release of this repository, with no account, identifier or usage data; the request carries only the app version and the usual browser-style headers. The AI quota: every five minutes, and when you open the panel, it asks each service you are signed in to how much of your plan is left. For Codex and Antigravity it runs their own command-line tools (`codex app-server`, `agy usage`), which ask with their own sign-in. For Claude it reads Claude Code's sign-in token from your keychain and sends it only to Anthropic's usage endpoint (`api.anthropic.com/api/oauth/usage`); the token stays in memory and is never refreshed, stored or logged by Wadang. When the token has expired, Wadang runs `claude mcp list`, at most once an hour, so that Claude Code renews its own sign-in; that command uses no prompt and no quota, and also checks the MCP servers you have set up in Claude Code. It reads battery data from the system (IORegistry `AppleSmartBattery`), the CPU and memory load, how many bytes have passed through the network ports, how the Mac is connected, the Wi-Fi signal and whether a proxy is set, but not the network's name or where you connect to. While the battery or the load is in the middle of the open panel it also reads how much CPU energy or CPU time each of your own processes has used (`proc_pid_rusage`), to show which apps they go to; these figures, like the quota figures, stay on your Mac and are not stored. It stores only your chosen time zone, which widgets and services show, the menu bar position and the last update check. It does not run in the App Sandbox, because the sandbox does not let an app read other processes' use.

## Build from source

Open `Wadang/Wadang.xcodeproj` in Xcode 26 and run the `Wadang` scheme. Unit tests are in `WadangTests`. There are no third-party dependencies.

`tools/render-*.sh` renders every state of the menu bar icon and the panel off screen into `build/render/`, which is handy for checking a visual change.

The battery figures come from private IORegistry keys. A macOS update may rename or remove them; Wadang then falls back to showing only the charge level.

## License

[MIT](LICENSE) © 2026 RaCoo Yang
