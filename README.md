# BarBarMan

> 一个面板，收纳整条菜单栏。 / One panel for your whole menu bar.

官网 / Website: <https://barbarman.hiimobapps.cn/> · [简体中文](https://barbarman.hiimobapps.cn/zh-CN/)

BarBarMan 是一款 macOS 26 菜单栏收纳工具。菜单栏只留下你在意的图标，其余全部收进一个 Liquid Glass 面板；在面板里点任何图标，都会打开它**原生**的菜单或弹窗，和直接在菜单栏里点击完全一致。

## 功能

| | |
|---|---|
| **一键收纳** | 除常驻图标外，所有菜单栏图标都会被收进面板，刘海屏也不会再"吃掉"图标 |
| **原生点击** | 面板中左键 / 右键 / ⌥ 点击都会转发给真实的图标，菜单和弹窗位置、高亮完全原生 |
| **三种面板样式** | 网格（默认）/ 列表 / 横条；实时图标画面，模板图标自动适配明暗 |
| **搜索** | 打开面板直接输入即可过滤，支持拼音（`wx` → 微信）；方向键 + 回车操作 |
| **布局管理** | 设置 › 布局：在「菜单栏 / 面板 / 隐藏」三区之间拖拽，立即生效；支持重命名 |
| **智能规则** | 满足条件时自动把图标请回菜单栏：电量、电源、Wi‑Fi、App 运行 / 前台、外接显示器、时间段 |
| **新图标提醒** | 新出现的图标自动进入面板并带蓝点 |
| **反馈与赞助** | 设置 › 支持与反馈（或右键菜单栏图标）：一键报告问题 / 建议新功能，自动附带版本信息；赞助入口 |
| **其它** | 开机启动、暂停收纳、菜单栏图标样式、首次启动引导、中英双语 |

## 构建

- macOS 26+，Xcode 26+
- 打开 `BarBarMan.xcodeproj`，选择 `BarBarMan` scheme 运行；或命令行：

```sh
xcodebuild -project BarBarMan.xcodeproj -scheme BarBarMan -configuration Debug \
  -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/BarBarMan.app
```

工程关闭了 App Sandbox（这类工具必须如此），因此不能上架 Mac App Store；分发请使用 Developer ID 签名 + 公证：

```sh
scripts/release.sh                                  # 归档 + Developer ID 签名 + DMG
NOTARY_PROFILE=BarBarMan scripts/release.sh         # 同时公证并装订（需先 notarytool store-credentials）
```

产物为 `build/release/BarBarMan.dmg`。未公证的 DMG 在其他 Mac 上会被 Gatekeeper 拦截，对外分发前请先公证。

## 权限

| 权限 | 用途 | 必需 |
|---|---|---|
| 辅助功能 | 识别图标所属 App、移动图标、模拟真实点击 | 是 |
| 屏幕录制 | 读取图标名称、在面板中显示图标实时画面 | 推荐（未授权时显示 App 图标） |
| 定位服务 | 仅在使用 Wi‑Fi 条件的智能规则时读取 Wi‑Fi 名称 | 否 |

捕获图标画面时 macOS 会短暂显示紫色录屏指示器，这是系统行为；BarBarMan 只捕获菜单栏图标的小窗口，且只在面板 / 设置打开时进行。

## 工作原理（macOS 26）

```
[ 被收纳的图标 … ] [ 分隔项 ] [ 常驻图标 … ] [ ◆ BarBarMan ] [ 控制中心 ] [ 时钟 ]
```

- **隐藏**：BarBarMan 拥有一个隐形分隔项，收纳时其长度设为 10,000 pt，把左侧所有图标推出屏幕。BarBarMan 图标始终紧贴控制中心，因此永远不会被刘海挡住。
- **识别**：macOS 26 中所有菜单栏图标窗口都由「控制中心」托管；BarBarMan 通过各 App 的 `AXExtrasMenuBar` 辅助功能元素与窗口位置匹配，确定图标归属。
- **点击**：用合成的 ⌘‑拖拽把图标临时移到 BarBarMan 图标旁，再合成一次真实点击；侦测到其菜单 / 弹窗关闭后，把图标放回原位。
- **画面**：屏幕外的图标窗口通过 `CGWindowListCreateImageFromArray` 捕获，并缓存到磁盘以便秒开。

## 目录结构

```
BarBarMan/
  App/              入口、AppDelegate、依赖装配、Dock 图标管理、赞助与反馈配置、调试命令
  Core/MenuBar/     菜单栏引擎：窗口扫描、归属识别、截图、事件合成、菜单追踪、MenuBarManager
  Core/Model/       设置、图标偏好、权限、登录项
  Core/Rules/       智能规则模型、系统状态监控、规则引擎
  UI/Panel/         面板（网格 / 列表 / 横条）
  UI/Settings/      设置窗口各页面
  UI/Onboarding/    首次启动引导
  UI/DesignSystem/  通用组件、菜单栏图标绘制
  Resources/        字符串目录（Localizable / InfoPlist）
Design/             App 图标渲染脚本与原图
.github/            Issue 模板（问题反馈 / 功能建议）、FUNDING.yml（仓库的 Sponsor 按钮）
```

## 调试

Debug 构建支持通过分布式通知驱动 App，便于脚本化测试：

```sh
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(
  .init("com.hiimobapps.BarBarMan.debug"), object: "panel", userInfo: nil, deliverImmediately: true)'
```

可用命令：`panel`、`close`、`settings:<page>`、`onboarding`、`style:<grid|list|bar>`、`query:<text>`、
`activate:<name>`、`section:<menuBar|panel|hidden>:<identifier>`、`dump[:path]`、`snapshot:<panel|settings|onboarding>:<path>`。

日志：`log stream --predicate 'subsystem == "com.hiimobapps.BarBarMan"' --level debug`

## 已知限制

- 仅支持 macOS 26；超宽分隔项技巧依赖 macOS 26 的菜单栏实现。
- 极少数基于 Electron 的图标会忽略合成点击，BarBarMan 会自动改用辅助功能「按下」动作。
- 多显示器下，若有显示器位于主屏左侧，被推出屏幕的图标坐标会落在其范围内（不影响使用）。

## 反馈

遇到问题或有新想法，欢迎[提交 Issue](https://github.com/glzlaohuai/BarBarMan/issues/new/choose)。在 App 内通过「设置 › 支持与反馈」或右键菜单栏图标 ›「发送反馈」提交，会自动填好 BarBarMan 版本、macOS 版本等（不含任何个人信息）。

## 赞助

BarBarMan 免费使用。如果它对你有帮助，欢迎通过 [GitHub Sponsors](https://github.com/sponsors/glzlaohuai) 支持它的开发，或者给仓库点个 ⭐。

### 配置赞助渠道（维护者）

App 内的赞助入口全部由 `BarBarMan/App/SupportLinks.swift` 决定，没有填写账号的渠道不会显示：

| 渠道 | 配置 |
|---|---|
| GitHub Sponsors | `githubSponsors`（需先在 github.com/sponsors 开通） |
| Buy Me a Coffee | `buyMeACoffee` |
| 爱发电 | `afdian` |
| 微信 / 支付宝收款码 | 把 `sponsor-wechat.png`、`sponsor-alipay.png`（也可以是 .jpg）放进 `BarBarMan/Resources/Sponsor/` 后重新构建 |

改动账号时，同步更新 `.github/FUNDING.yml`（仓库页的 Sponsor 按钮）和本节的链接。
