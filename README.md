<p align="center"><img src="docs/images/icon.png" width="128" alt="Wadang app icon: a round tile end of paper tape with four scrolls"></p>

# Wadang 瓦当

English · [简体中文](README.zh-Hans.md)

The state of your Mac in the menu bar, quiet until something wants a look, and a panel of cut paper under it.

*Wadang* (瓦当) are the round carved tile ends that line the eaves of a traditional Chinese roof, one after another along the top edge. Wadang does the same along the top edge of your screen.

<p align="center">
  <img src="docs/images/menu-bar.png" width="468" alt="The menu bar item on a light and a dark menu bar: the time and a small yellow face; with no connection; with the CPU too busy">
</p>
<p align="center">
  <img src="docs/images/panel.png" width="400" alt="The panel: the CPU large on the left, the time, the network, the battery and the AI quota on the right, each a figure over a window in which paper rises">
  <img src="docs/images/panel-dark.png" width="400" alt="The panel in dark mode, with the memory short and a quota used too fast: both blocks are red">
</p>
<p align="center">
  <img src="docs/images/load.png" width="400" alt="A click on the load: which apps use the CPU">
  <img src="docs/images/battery.png" width="400" alt="A click on the battery, in dark mode: time to full, watts supplied and used, and which apps use them">
</p>

## Widgets

In the menu bar there is only the time and Xiaoyuan (小圆), a small yellow face. Xiaoyuan is your Mac: it breathes calmly while there is little to do and faster the more there is, pants when the load is too much, shrinks and droops as the battery or a quota runs out, and looks about when there is no network. When something is wrong it holds up a red mark that says what. While all is well it says nothing unless you move the pointer onto it. Click it and Xiaoyuan hops down into the panel, next to what it is about.

On the panel each widget is one large figure over a window in which paper rises with it, always in the same place. A red block means one thing: look here first. Click a block for more.

**Load** tells how hard the Mac is working: the CPU in use, and under it the app using the most. When the memory runs short, the figure is the memory pressure instead, the system's own measure. Click it to see which apps use the CPU and which hold the memory.

**Network** tells whether you are connected and how fast. The figure is the speed down; the light wave is the same and the dark one the speed up, from 10 KB/s to 1 GB/s. In the corner is how you are connected, Wi-Fi with its signal or a cable, under an arch when it goes through a VPN or a proxy.

**Battery** replaces the system battery icon and sits where it used to be. On battery the pale strip at the top of the level is what the next half hour will use; on the charger there is a bolt. Click it for the time to full or empty, the watts the charger supplies and the Mac uses, and the apps using the most.

**AI quota** shows what is left of your Claude Code, Codex and Antigravity plans, for whichever of them are installed and signed in on this Mac. The block stands for the one that is tightest, with a small mark where you would be if you spread the quota evenly until it refills. Click it for all of them, and then one for its own quotas.

**Clock** adds a clock for any time zone. Click the city to pick another; the list shows the time in each and whether it is day or night there.

More widgets will follow.

## Install

Download the latest `.dmg` from [Releases](https://github.com/RacYang/wadang/releases), open it and drag Wadang to Applications. The app is signed with Developer ID and notarized by Apple.

To replace the system battery icon, turn it off in System Settings › Control Center › Battery › Show in Menu Bar, then hold ⌘ and drag Wadang's icon where you want it; macOS keeps it there. The network widget shows the Wi-Fi signal too, so you can also turn the system's Wi-Fi icon off there (Wi-Fi › Show in Menu Bar). Right-click Wadang's icon to choose which widgets show (菜单栏显示) and which services count (额度显示). "Open at Login" and "Check for Updates" (检查更新…) are in the same menu. When a newer version is out, that item turns into a download link for its dmg; open it and drag the new Wadang over the old one.

**Requirements:** macOS 26 or later. The interface is currently in Simplified Chinese only.

## Privacy

Wadang runs on your Mac and collects nothing. It goes online for two things. The update check: once a day, and when you choose "检查更新…", it asks the GitHub API for the latest release of this repository, with no account, identifier or usage data; the request carries only the app version and the usual browser-style headers. The AI quota: every five minutes, and when you open the panel, it asks each service you are signed in to how much of your plan is left. For Codex and Antigravity it runs their own command-line tools (`codex app-server`, `agy usage`), which ask with their own sign-in. For Claude it reads Claude Code's sign-in token from your keychain and sends it only to Anthropic's usage endpoint (`api.anthropic.com/api/oauth/usage`); the token stays in memory and is never refreshed, stored or logged by Wadang. When the token has expired, Wadang runs `claude mcp list`, at most once an hour, so that Claude Code renews its own sign-in; that command uses no prompt and no quota, and also checks the MCP servers you have set up in Claude Code. It reads battery data from the system (IORegistry `AppleSmartBattery`), the CPU and memory load, how many bytes have passed through the network ports, how the Mac is connected, the Wi-Fi signal and whether a proxy is set, but not the network's name or where you connect to. While the panel is open with the load on it, or the battery's list is open, it also reads how much CPU time, CPU energy and memory each of your own processes uses (`proc_pid_rusage`), to show which apps they go to; these figures, like the quota figures, stay on your Mac and are not stored. It stores only your chosen time zone, which widgets and services show, the menu bar position and the last update check. It does not run in the App Sandbox, because the sandbox does not let an app read other processes' use.

## Build from source

Open `Wadang/Wadang.xcodeproj` in Xcode 26 and run the `Wadang` scheme. Unit tests are in `WadangTests`. There are no third-party dependencies.

`tools/render-*.sh` renders every state of the menu bar item and the panel off screen into `build/render/`, which is handy for checking a visual change.

The battery figures come from private IORegistry keys. A macOS update may rename or remove them; Wadang then falls back to showing only the charge level.

## License

The code is [MIT](LICENSE) © 2026 RaCoo Yang. Xiaoyuan, the small yellow face, is not part of it: all rights reserved, see [ARTWORK.md](ARTWORK.md).
