# macOS 桌面实时小组件

用纯 Swift 做一个**真正贴在桌面上、能秒级刷新**的数据小组件。不需要 Xcode 工程，不需要第三方库，一条命令编译出 `.app`。

![macOS](https://img.shields.io/badge/macOS-13.0%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange)

---

## 先说清楚一件事

**macOS 原生桌面小组件（WidgetKit）做不到实时刷新。**

系统给小组件的刷新预算是每天几十次、最小间隔约 5 分钟，而且刷新时机由系统决定，开发者管不了。所以只要你要的是「实时」「秒级」「24 小时不停」，WidgetKit 这条路就走不通。

这个项目换了个思路：用一个无边框 `NSPanel` + SwiftUI 自绘卡片，自己控制定时器。**能做到每 1 秒刷新一次，CPU 占用可忽略。**

代价是它不会出现在系统的「编辑小组件」面板里 —— 换成的是完全自由的样式和真正实时的数据。

## 特性

- **秒级刷新** — 刷新间隔 1/2/5/10/30 秒可选，默认 2 秒
- **贴在桌面上** — 层级在桌面图标之上、所有普通窗口之下，跟系统小组件同层
- **可拖动、记忆位置** — 拖动后重启仍在原位置，像素级精确
- **内容自适应高度** — 加减数据行时窗口自动贴合
- **开机自启** — 右键菜单一键开启（Apple `SMAppService`）
- **合盖唤醒自动重连** — 睡眠会让定时器停摆，已处理
- **涨红跌绿** — 遵循国内股市习惯
- **零依赖** — 只用系统框架，编译产物约 430KB

## 快速开始

```bash
git clone <this-repo> && cd <this-repo>
./scripts/scaffold_widget.sh ~/Desktop/MyWidget "我的小组件" local.my.widget
open ~/Desktop/MyWidget/GoldWidget.app
```

默认模板展示**伦敦金价格 + 上证指数/深证成指/创业板指/科创50**：

```
┌─────────────────────────────┐
│ ● 伦敦金（现货黄金）   22:19:00 │
│ $3,727.66                    │
│ ▲ +44.96 +1.22%              │
│ ───────────────────────────  │
│ 上证指数      3,629.10  -0.65 │
│ 深证成指     10,684.36  -1.03 │
│ 创业板指      2,316.96  -0.96 │
│ 科创 50       1,347.97  -2.82 │
│ ● 实时 · 2s                   │
└─────────────────────────────┘
```

## 操作方式

**卡片上右键**，可以看到全部操作：

| 菜单项 | 作用 |
|---|---|
| 复制黄金价格 | 复制到剪贴板 |
| 显示 / 隐藏 A 股指数 | 收成只显示金价 |
| 切换到伦敦金 / 纽约黄金 | 切换主标的 |
| 刷新频率 | 1 / 2 / 5 / 10 / 30 秒 |
| 立即刷新 | 手动刷一次 |
| **临时置顶** | 卡片被窗口盖住时用它，方便拖动 |
| 开机自启 | 开关 |
| 隐藏悬浮窗 | 隐藏（Dock 会出现图标，点它召回） |
| 退出 | 关闭程序 |

**拖动**：按住卡片直接拖。如果卡片被窗口挡住了，先右键「临时置顶」。

## 换成你自己的数据

三步：

**1. 改数据源** — 编辑 `Sources/GoldWidget/QuoteService.swift` 的 `fetchBatch` 和解析函数。

**2. 改标的列表** — 编辑 `Sources/GoldWidget/Models.swift` 的 `DataSource`。

**3. 改界面** — 编辑 `Sources/GoldWidget/WidgetView.swift`。

改完重新编译：

```bash
./build.sh
```

**验证接口是否还通**：

```bash
./scripts/check_data_source.sh
```

会检查接口连通性、GBK 解码、以及关键字段位置是否与代码假设一致。

## 踩过的坑（改代码前请先看）

这些坑现象都很「莫名」，根因都在 macOS 机制细节里。完整分析见 [`references/pitfalls.md`](references/pitfalls.md)，这里列结论：

| 现象 | 根因 | 正确做法 |
|---|---|---|
| 窗口完全拖不动 | `isMovableByWindowBackground` 询问的是 hitTest 命中的**最内层**视图，`NSHostingView` 子视图返回 `false` | 在 `NSPanel.sendEvent` 里自己接管左键 |
| 重启后位置漂移 | `didMoveNotification` 在拖拽**过程中**持续触发，存到中间帧 | mouseUp 时直接写 `frame.origin` |
| 卡片右侧白边 | SwiftUI `.shadow` 会撑大 `fittingSize`，窗口比卡片宽 | 去掉 SwiftUI 阴影，用 `NSWindow.hasShadow` |
| 高度不跟随内容 | AppKit 没有「内容撑开窗口」的机制 | `GeometryReader` + `onChange` 上报高度 |
| 贴在桌面后点不到 | 层级低于普通窗口，被遮挡就不可交互 —— **这不是 bug** | 配一个「临时置顶」开关 |
| 隐藏后找不回程序 | `LSUIElement` + `.accessory` 没有 Dock 图标，菜单栏图标一删就断链 | 隐藏时切 `.regular` 让 Dock 图标出现 |

## 行情接口

项目已验证过的数据源（2026-12 实测）：

| 数据源 | 状态 | 需要 Key |
|---|---|---|
| 新浪 `hq.sinajs.cn` | ✅ 首选 | 否 |
| `api.gold-api.com` | ✅ 备用（仅现价） | 否 |
| `forex-data-feed.swissquote.com` | ✅ 可用 | 否 |
| Yahoo Finance | ❌ 被反爬拦截 | 否 |
| `stooq.com` | ❌ JS challenge | 否 |
| `metals.dev` | ❌ demo key 失效 | 是 |

字段位置、编码处理等细节见 [`references/data-sources.md`](references/data-sources.md)。

> ⚠️ 这些都是免费的公开接口，没有 SLA。接口字段随时可能变，上线前务必跑 `check_data_source.sh` 验证。

## 交易时段

- **A 股**：09:30–11:30、13:00–15:00（工作日）
- **伦敦金 / COMEX**：接近 24 小时（周一至周五）

两者时段不同，收盘后会出现「金价还在动、指数不动」的现象，属正常。卡片会用**时间戳是否变化**来判断行情是否真的在跳，休市时状态显示「行情暂停（休市）」而不是假装「实时」。

## 作为 Skill 使用

本仓库同时也打包成 WorkBuddy / Claude Code 的 Skill，放在 `SKILL.md`，安装后 AI 可以直接帮你生成和修改这类小组件。

已打包的版本：`mac-desktop-widget.skill`

## 环境要求

- macOS 13.0 或更高
- Xcode Command Line Tools（`xcode-select --install`）
- Apple Silicon 或 Intel 均可（构建脚本自动识别架构）

## License

MIT
