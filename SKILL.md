---
name: mac-desktopgold-widget
description: 在 macOS 上构建「桌面级实时数据悬浮小组件」——纯 Swift + NSPanel 自绘，可秒级刷新、贴在桌面底层、可拖动、记忆位置、开机自启。适用于任何需要常驻桌面实时查看数据的场景（股票/金价/汇率/服务器监控/系统状态等）。触发场景：用户要在 Mac 桌面上做一个实时刷新、24 小时常驻的数据小组件或悬浮窗；用户问「Mac 能不能做桌面小组件实时更新」；用户明确要桌面小组件但需要秒级刷新（WidgetKit 做不到时的替代方案）。
license: MIT
metadata:
  author: ianston
  version: 1.0.0
---

# macOS 桌面实时小组件

用一个无边框 `NSPanel` + SwiftUI 自绘卡片，做一个真正贴在桌面上、能秒级刷新的数据小组件。

## 先纠正一个常见前提错误

**WidgetKit 原生桌面小组件做不到实时刷新。** 系统给小组件的刷新预算是每天几十次、最小间隔约 5 分钟，且刷新时机由系统决定，开发者无法控制。

所以只要用户说的是「实时」「秒级」「24 小时不停更新」，就**不要用 WidgetKit**，直接用本 skill 的 NSPanel 方案。反过来说：如果用户坚持要「和系统小组件放在一起、能进编辑模式拖来拖去」，那只能接受分钟级刷新，两者不可兼得。

## 快速开始

```bash
# 1. 生成项目并编译（会输出 .app）
scripts/scaffold_widget.sh ~/Desktop/MyWidget "我的小组件" local.my.widget

# 2. 双击运行
open ~/Desktop/MyWidget/GoldWidget.app
```

生成的项目结构：

```
MyWidget/
├── Sources/GoldWidget/
│   ├── Models.swift          # 数据结构、主题配色、标的配置
│   ├── QuoteService.swift    # 网络抓取与解析（改数据源在这里）
│   ├── AppState.swift        # 状态管理、定时器、缓存
│   ├── WidgetView.swift      # 界面（改显示在这里）
│   ├── FloatingPanel.swift   # 窗口：层级、拖动、位置记忆
│   ├── LaunchAtLogin.swift   # 开机自启
│   └── GoldWidgetApp.swift   # 入口
├── build.sh
└── GoldWidget.app
```

编译命令核心是 `xcrun swiftc -parse-as-library -framework SwiftUI -framework AppKit`，不需要 Xcode 工程文件，也不依赖任何第三方库。

## 换数据源

模板默认抓新浪财经（金价 + A 股指数）。换数据源只需要改 `QuoteService.swift` 里的 `fetchBatch` 和解析函数，同时调整 `Models.swift` 的 `DataSource` 列表。

改完先跑一遍自检，确认接口还通、字段位置没变：

```bash
scripts/check_data_source.sh
```

**新浪接口的已知约束（都已踩过）：**
- 必须带请求头 `Referer: https://finance.sina.com.cn`，否则返回空
- 返回是 **GBK 编码**，需要用 `CFStringEncodings.GB_18030_2000` 转码
- 支持逗号批量：`list=hf_XAU,sh000001,sz399001` 一次拿多条，比逐个请求省很多
- **不同品种字段顺序完全不同**，绝不能共用一套解析，详见 `references/data-sources.md`

## 调整显示

改 `WidgetView.swift`。常用位置：

- 主价格字号：`primarySection` 里的 `.font(.system(size: 30 ...))`
- 卡片宽度：`body` 上的 `.frame(width: 236)`
- 涨跌配色：`Models.swift` 的 `Theme`（**A 股习惯涨红跌绿，默认已按国内习惯设置**）
- 列表行：`indexRow`，增减行数会自动撑开窗口高度

## 必须知道的六个坑

这些都是实测踩出来的，改代码时容易踩回去。详细原因和验证方式见 `references/pitfalls.md`，这里只列结论：

1. **窗口拖不动** → 不能靠 `isMovableByWindowBackground`，必须在 `NSPanel.sendEvent` 里自己接管鼠标事件。
2. **位置记忆漂移** → 不能用 `didMoveNotification`（拖拽中途就触发，存到中间帧），要 mouseUp 时直接写 `frame.origin`。
3. **右侧出现白边** → SwiftUI 的 `.shadow` 会撑大 `fittingSize`，改用 `NSWindow.hasShadow`。
4. **窗口高度不跟随内容** → SwiftUI 没有「内容撑开窗口」的回调，用 `GeometryReader` + `onChange` 上报高度。
5. **层级设置** → 要贴桌面就用 `CGWindowLevelForKey(.desktopIconWindow) + 1`；代价是被窗口遮挡时点不到，需配一个「临时置顶」。
6. **删掉菜单栏图标前先确认召回路径** → 否则隐藏后用户无法找回。

## 交付前自检

```bash
scripts/verify_widget.sh /path/to/GoldWidget.app
```

检查项：app bundle 结构、可执行位、Info.plist 关键键、代码签名、进程能否启动、窗口层级是否正确。

## 参考文档

- `references/pitfalls.md` — 每个坑的现象、根因、正确写法、验证方法（改代码前先看）
- `references/data-sources.md` — 实测过的行情接口对照表，含字段位置与失效情况
