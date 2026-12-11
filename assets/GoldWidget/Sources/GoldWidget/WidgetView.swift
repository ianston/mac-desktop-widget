import SwiftUI
import AppKit

// MARK: - 主卡片视图

struct WidgetView: View {
    @ObservedObject var state: AppState
    var compact: Bool = false

    private var q: Quote { state.quote }
    private var tint: Color { Theme.color(for: state.quote) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 主标：黄金
            primarySection
                .padding(.horizontal, compact ? 12 : 14)
                .padding(.top, compact ? 11 : 14)

            // A股指数
            if state.showIndices && !state.indices.isEmpty {
                indicesSection
                    .padding(.horizontal, compact ? 12 : 14)
                    .padding(.top, 10)
            }

            footer
                .padding(.horizontal, compact ? 12 : 14)
                .padding(.top, 8)
                .padding(.bottom, compact ? 10 : 12)
        }
        .frame(width: compact ? 200 : 236, alignment: .leading)
        .background(background)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        // 阴影交给 NSWindow 绘制：SwiftUI 的 shadow 会撑大 fittingSize，
        // 导致窗口比卡片宽，右侧露出底色白边
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { reportHeight(geo.size.height) }
                    .onChange(of: geo.size.height) { h in reportHeight(h) }
            }
        )
        .contextMenu { menuItems }
    }

    // MARK: 尺寸上报（内容高度变化时让窗口贴合）

    private func reportHeight(_ h: CGFloat) {
        guard h > 10 else { return }
        WindowController.shared.applyContentHeight(h)
    }

    // MARK: 主标区块

    private var primarySection: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            // 标题行
            HStack(spacing: 5) {
                Circle()
                    .fill(state.isStale ? Color.orange : Theme.down)
                    .frame(width: 5, height: 5)
                    .opacity(state.isStale ? 1 : 0.85)

                Text(q.name.isEmpty ? state.source.title : q.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Text(q.time)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.34))
            }

            // 价格
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("$")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
                Text(fmt(q.price))
                    .font(.system(size: compact ? 25 : 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .contentTransition(.numericText())
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            // 涨跌
            HStack(spacing: 5) {
                Image(systemName: q.isUp ? "arrowtriangle.up.fill"
                      : (q.isDown ? "arrowtriangle.down.fill" : "minus"))
                    .font(.system(size: 7, weight: .bold))
                Text(fmtSigned(q.change, 2))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text("\(fmtSigned(q.changePct))%")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.12), in: Capsule())
        }
    }

    // MARK: 指数区块

    private var indicesSection: some View {
        VStack(spacing: 0) {
            Divider().overlay(Color.white.opacity(0.08))
                .padding(.bottom, 6)

            ForEach(Array(state.indices.enumerated()), id: \.offset) { i, idx in
                if i > 0 { Spacer().frame(height: 5) }
                indexRow(idx)
            }
        }
    }

    private func indexRow(_ idx: Quote) -> some View {
        let c = Theme.color(for: idx)

        return HStack(spacing: 4) {
            Text(idx.name)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)

            Spacer(minLength: 0)

            Text(fmt(idx.price, 2))
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(c)
                .monospacedDigit()
                .lineLimit(1)

            Text(fmtSigned(idx.changePct))
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(c.opacity(0.9))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
                .lineLimit(1)
        }
    }

    // MARK: 底部状态

    private var footer: some View {
        HStack(spacing: 4) {
            if let err = state.lastError {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 7.5))
                Text(err).font(.system(size: 9))
            } else if state.isStale {
                Image(systemName: "pause.circle")
                    .font(.system(size: 7.5))
                Text("行情暂停（休市）").font(.system(size: 9))
            } else {
                Circle().fill(Theme.down).frame(width: 3.5, height: 3.5)
                Text("实时 · \(Int(state.interval))s").font(.system(size: 9))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white.opacity(0.28))
    }

    // MARK: 背景

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.11, green: 0.115, blue: 0.13),
                         Color(red: 0.055, green: 0.058, blue: 0.07)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [tint.opacity(0.14), .clear],
                center: .topLeading, startRadius: 2, endRadius: 200
            )
        }
    }

    // MARK: 右键菜单

    @ViewBuilder
    private var menuItems: some View {
        Button("复制黄金价格") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(fmt(q.price), forType: .string)
        }

        Divider()

        Button(state.showIndices ? "隐藏 A 股指数 ✓" : "显示 A 股指数") {
            state.toggleIndices()
        }

        Divider()

        Button("切换到伦敦金") { state.setSource(.london) }
        Button("切换到纽约黄金") { state.setSource(.comex) }

        Divider()

        Menu("刷新频率") {
            ForEach([1, 2, 5, 10, 30], id: \.self) { sec in
                Button(state.interval == Double(sec) ? "\(sec) 秒 ✓" : "\(sec) 秒") {
                    state.interval = Double(sec)
                }
            }
        }

        Button("立即刷新") { state.refresh() }

        Divider()

        Button(WindowController.shared.isOnTop ? "回到桌面底层（默认）" : "临时置顶（方便拖动）") {
            WindowController.shared.setOnTop(!WindowController.shared.isOnTop)
        }

        Button(LaunchAtLogin.isEnabled ? "关闭开机自启 ✓" : "开机自启") {
            if LaunchAtLogin.isEnabled {
                LaunchAtLogin.disable()
            } else {
                LaunchAtLogin.enable()
            }
        }

        Button("隐藏悬浮窗") { WindowController.shared.hideAndRemember() }
        Button("退出") { NSApp.terminate(nil) }
    }
}
