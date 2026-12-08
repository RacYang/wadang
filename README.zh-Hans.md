<p align="center"><img src="docs/images/icon.png" width="128" alt="瓦当图标：纸胶带贴成的圆形瓦当，四个卷涡"></p>

# 瓦当 Wadang

[English](README.md) · 简体中文

macOS 菜单栏上一排精心绘制的小组件。

瓦当是古建筑檐口一排圆形的瓦头，刻着纹样，沿屋檐一个接一个排开。瓦当这个应用排在屏幕的顶边。

<p align="center">
  <img src="docs/images/battery.png" width="300" alt="电池卡片：电量表盘、供电与用电瓦数">
  <img src="docs/images/clock.png" width="300" alt="时钟卡片：所选城市一天里太阳的轨迹">
</p>

## 小组件

**电池**：替代系统的电池图标，放在它原来的位置。图标不只显示电量，还预告接下来半小时的走向，充电时带箭头。点开是一个表盘：电量、充满或用完还要多久、充电器供了多少瓦、整机用了多少瓦，供电和用电各有一道电流脉冲。

**时钟**：新增一个可选时区的时钟。点开是那座城市的一天：从零点到零点太阳的真实轨迹、真实月相的月亮，以及本地时间在同一天里的位置。

之后还会加入更多小组件。

## 安装

从 [Releases](https://github.com/RacYang/wadang/releases) 下载最新的 `.dmg`，打开后把瓦当拖进「应用程序」。应用经 Developer ID 签名并通过 Apple 公证。

要替代系统电池图标：在「系统设置 › 控制中心 › 电池」关掉「在菜单栏中显示」，再按住 ⌘ 把瓦当的图标拖到想要的位置。右键图标的菜单里有「登录时打开」和「检查更新…」。有新版本时这一项会变成「下载 x.y.z…」，点它下载 dmg，打开后把新的瓦当拖进去替换旧的。

**系统要求**：macOS 26 或更新。界面目前只有简体中文。

## 隐私

瓦当在你的 Mac 上运行，不收集任何数据。它唯一的联网是检查新版本：每天一次，以及你点「检查更新…」时，向 GitHub API 查询本仓库的最新发布，不带账号、标识或使用数据，请求里只有应用版本号和常规的请求头。它从系统读取电池数据（IORegistry 的 `AppleSmartBattery`），只保存你选的时区、图标位置和上次检查更新的时间，运行在 App Sandbox 里。

## 从源码构建

用 Xcode 26 打开 `Wadang/Wadang.xcodeproj`，运行 `Wadang` scheme。单元测试在 `WadangTests`。没有第三方依赖。

`tools/render-*.sh` 会把全部图标状态、电池卡片和时钟卡片离屏渲染到 `build/render/`，方便核对视觉改动。

电池数据来自 IORegistry 的非公开键，系统升级可能改名或去掉它们；那时瓦当退回只显示电量。

## 许可证

[MIT](LICENSE) © 2026 RaCoo Yang
