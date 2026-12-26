// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var store: AppStore
    let onOpenSettings: () -> Void

    private var needsScrolling: Bool {
        let enabledServers = store.config.servers.filter(\.enabled)
        let remoteVPNCards = enabledServers.filter { !($0.mihomoRoot ?? "").isEmpty }.count
        let systemCards = store.config.usesSeparateSystemMenuBar
            ? 0
            : ((store.config.localSystem.enabled ? 1 : 0) + enabledServers.count)
        let totalCards =
            store.config.providers.filter(\.enabled).count +
            (store.config.vpn.enabled ? 1 : 0) +
            remoteVPNCards +
            systemCards
        return totalCards > 8
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if needsScrolling {
                ScrollView {
                    cardsStack
                        .id(lang)
                }
                .frame(maxHeight: 680)
            } else {
                cardsStack
                    .id(lang)
            }

            Divider()
            footerBar
        }
        .frame(width: 356)
        .fixedSize(horizontal: true, vertical: !needsScrolling)
    }

    private var cardsStack: some View {
        VStack(spacing: 8) {
            if let err = store.configError {
                errorBanner(err)
            }

            let enabledProviders = store.config.providers.filter(\.enabled)
            if enabledProviders.isEmpty {
                emptyProvidersCard
            } else {
                ForEach(enabledProviders) { provider in
                    ProviderCardView(
                        provider: provider,
                        snapshot: store.providerSnapshots[provider.id],
                        config: store.config,
                        now: store.now
                    )
                }
            }

            if store.config.vpn.enabled {
                VPNCardView(
                    status: store.vpnStatus,
                    isRestarting: store.isRestartingLocalVPN,
                    actionError: store.localVPNActionError,
                    onRestart: { store.restartLocalVPN() },
                    onOpenTerminal: { store.openVPNInTerminal() }
                )
            }

            ForEach(store.config.servers.filter { $0.enabled && !($0.mihomoRoot ?? "").isEmpty }) { server in
                RemoteVPNCardView(
                    server: server,
                    serverStatus: store.serverSnapshots[server.id],
                    isRestarting: store.restartingServerVPNIds.contains(server.id),
                    actionError: store.remoteVPNActionErrors[server.id],
                    onRestart: { store.restartRemoteVPN(server: server) },
                    onOpenTerminal: { store.openRemoteVPNInTerminal(host: server.sshHost) }
                )
            }

            if !store.config.usesSeparateSystemMenuBar {
                if store.config.localSystem.enabled {
                    LocalMacCardView(
                        snapshot: store.localSystemSnapshot,
                        onOpenActivityMonitor: { store.openActivityMonitor() }
                    )
                }

                ForEach(store.config.servers.filter(\.enabled)) { server in
                    ServerCardView(
                        server: server,
                        status: store.serverSnapshots[server.id],
                        isLiveStreaming: store.liveStreamingServerIds.contains(server.id),
                        onOpenSSH: { store.openSSHInTerminal(host: server.sshHost) }
                    )
                }
            }
        }
        .padding(10)
    }

    private var lang: ResolvedLanguage {
        store.config.language.resolved
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, in: lang)
    }

    private var headerBar: some View {
        HStack(spacing: 7) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
            Text(store.config.usesSeparateSystemMenuBar ? t("PulsarBar · 用量", "PulsarBar · Usage") : "PulsarBar")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Menu {
                ForEach(CompactStyle.allCases, id: \.self) { style in
                    Button {
                        store.setCompactStyle(style)
                    } label: {
                        HStack {
                            Text(style.displayName(in: lang))
                            if store.config.displayMode == .merged && store.config.compactStyle == style {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button {
                    store.setSeparateMode()
                } label: {
                    HStack {
                        Text(t("独立图标模式", "Separate Items Mode"))
                        if store.config.displayMode == .separate {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Text(store.config.displayMode == .merged ? store.config.compactStyle.shortLabel(in: lang) : t("独立图标", "Separate"))
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15))
                    .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(t("一键切换菜单栏视觉样式", "Switch menu bar layout style"))

            RefreshIntervalButton(
                intervalText: formatRefreshInterval(store.config.refreshIntervalSeconds),
                isRefreshing: store.isRefreshingProviders || store.isRefreshingVPN || store.isRefreshingServers,
                isLive: false,
                helpText: t(
                    "立即刷新全部状态（AI 额度每 \(formatRefreshIntervalLong(store.config.refreshIntervalSeconds, in: lang))自动刷新）",
                    "Refresh all now (AI quotas auto-refresh every \(formatRefreshIntervalLong(store.config.refreshIntervalSeconds, in: lang)))"
                ),
                action: { store.refreshAll() }
            )

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .help(t("打开偏好设置", "Open Preferences"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var footerBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                Button("config.json") {
                    store.openConfigInEditor()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                Button(t("设置", "Settings")) {
                    onOpenSettings()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Spacer()

                Button(t("退出", "Quit")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            PopoverCopyrightBar(lang: lang)
        }
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 8)
    }

    private var emptyProvidersCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(t("尚未启用 AI 提供商", "No AI Providers Enabled"))
                    .font(.system(size: 12.5, weight: .semibold))
            }

            Text(t(
                "点击自动扫描本机已安装的 AI 编程工具（Antigravity、Codex、Claude、Cursor、Gemini 等），或在偏好设置中手动添加。",
                "Auto-detect locally installed AI coding tools (Antigravity, Codex, Claude, Cursor, Gemini, etc.), or add providers manually in Preferences."
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if let msg = store.autoDetectMessage, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    _ = store.autoDetectAndMergeProviders()
                } label: {
                    Label(t("自动扫描本机工具", "Auto-Detect Tools"), systemImage: "sparkle.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(t("偏好设置", "Preferences")) {
                    onOpenSettings()
                }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 11))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(3)
            Spacer()
            Button(t("修复", "Fix")) { store.openConfigInEditor() }
                .font(.system(size: 11))
        }
        .padding(8)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Dedicated System & Server Popover

struct SystemPopoverView: View {
    @ObservedObject var store: AppStore
    let onOpenSettings: () -> Void

    private var needsScrolling: Bool {
        let count = (store.config.localSystem.enabled ? 1 : 0) + store.config.servers.filter(\.enabled).count
        return count > 5
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if needsScrolling {
                ScrollView {
                    cardsStack
                        .id(lang)
                }
                .frame(maxHeight: 680)
            } else {
                cardsStack
                    .id(lang)
            }

            Divider()
            footerBar
        }
        .frame(width: 356)
        .fixedSize(horizontal: true, vertical: !needsScrolling)
    }

    private var cardsStack: some View {
        VStack(spacing: 8) {
            if store.config.localSystem.enabled {
                LocalMacCardView(
                    snapshot: store.localSystemSnapshot,
                    onOpenActivityMonitor: { store.openActivityMonitor() }
                )
            }

            ForEach(store.config.servers.filter(\.enabled)) { server in
                ServerCardView(
                    server: server,
                    status: store.serverSnapshots[server.id],
                    isLiveStreaming: store.liveStreamingServerIds.contains(server.id),
                    onOpenSSH: { store.openSSHInTerminal(host: server.sshHost) }
                )
            }

            if !store.config.localSystem.enabled && store.config.servers.filter(\.enabled).isEmpty {
                Text(t("尚未启用本机或服务器监控，可在偏好设置中开启。", "Local Mac and server monitoring are disabled. Enable them in Preferences."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            }
        }
        .padding(10)
    }

    private var lang: ResolvedLanguage {
        store.config.language.resolved
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, in: lang)
    }

    private var headerBar: some View {
        let liveInterval = store.isSystemPopoverVisible ? 1 : store.config.localSystem.refreshIntervalSeconds
        let localBgText = formatRefreshIntervalLong(store.config.localSystem.refreshIntervalSeconds, in: lang)
        let serverBgText = formatRefreshIntervalLong(store.config.serverRefreshIntervalSeconds, in: lang)

        return HStack(spacing: 7) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
            Text(t("PulsarBar · 系统", "PulsarBar · System"))
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Menu {
                ForEach(SystemMenuBarStyle.allCases, id: \.self) { style in
                    Button {
                        store.setSystemMenuBarStyle(style)
                    } label: {
                        HStack {
                            Text(style.displayName(in: lang))
                            if store.config.localSystem.menuBarStyle == style {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(store.config.localSystem.menuBarStyle.shortLabel(in: lang))
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.10))
                    .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(t("一键切换系统监控菜单栏显示样式", "Switch system menu bar style"))

            RefreshIntervalButton(
                intervalText: formatRefreshInterval(liveInterval),
                isRefreshing: store.isRefreshingServers,
                isLive: store.isSystemPopoverVisible,
                helpText: t(
                    "立即刷新本机与服务器（展开时每秒实时刷新，收起后本机每 \(localBgText)、服务器每 \(serverBgText)后台刷新）",
                    "Refresh Mac and servers (1s live while open, background \(localBgText) local and \(serverBgText) server)"
                ),
                action: { store.refreshSystemAll() }
            )

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .help(t("打开偏好设置", "Open Preferences"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var footerBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                Button(t("活动监视器", "Activity Monitor")) {
                    store.openActivityMonitor()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                Button("config.json") {
                    store.openConfigInEditor()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                Button(t("设置", "Settings")) {
                    onOpenSettings()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

                Spacer()

                Button(t("退出", "Quit")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            PopoverCopyrightBar(lang: lang)
        }
        .padding(.horizontal, 12)
        .padding(.top, 7)
        .padding(.bottom, 8)
    }
}

// MARK: - Local Mac Card (htop CPU/Mem + Dual Sparkline Network & Disk I/O Tiles)

private struct LocalMacCardView: View {
    let snapshot: LocalSystemSnapshot?
    let onOpenActivityMonitor: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                    .help(L10n.text("本机原生采集：面板打开每秒刷新，关闭按设定间隔更新菜单栏", "Native telemetry: 1s live while open, background interval when closed"))
                Text("Mac")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if let snap = snapshot {
                    Text(L10n.text(
                        "\(snap.chipName) · \(snap.cores) 核 · \(snap.memTotalGBText)G",
                        "\(snap.chipName) · \(snap.cores) Cores · \(snap.memTotalGBText)G"
                    ))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Button(L10n.text("监视器", "Monitor"), action: onOpenActivityMonitor)
                    .font(.system(size: 10.5))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
                    .help(L10n.text("打开 macOS 活动监视器", "Open macOS Activity Monitor"))
            }

            if let snap = snapshot {
                VStack(alignment: .leading, spacing: 5) {
                    cpuRow(snap: snap)
                    memRow(snap: snap)
                }

                HStack(spacing: 6) {
                    telemetryTile(
                        title: L10n.text("实时网络", "Network"),
                        badge: snap.netInterfaceName,
                        primaryHistory: snap.netDownHistory,
                        secondaryHistory: snap.netUpHistory,
                        primaryColor: .cyan,
                        secondaryColor: .purple,
                        minScale: 64 * 1024,
                        row1Symbol: "↓",
                        row1Value: ByteRateFormatter.popoverFull(snap.netDownBytesPerSec),
                        row1Active: snap.netDownBytesPerSec >= 10_000,
                        row1Color: .cyan,
                        row2Symbol: "↑",
                        row2Value: ByteRateFormatter.popoverFull(snap.netUpBytesPerSec),
                        row2Active: snap.netUpBytesPerSec >= 10_000,
                        row2Color: .purple
                    )
                    .help(L10n.text(
                        "物理网卡 \(snap.netInterfaceName) 实时吞吐（已排除 utun/lo 防 VPN 重复计数）\n下行：\(ByteRateFormatter.popoverFull(snap.netDownBytesPerSec))\n上行：\(ByteRateFormatter.popoverFull(snap.netUpBytesPerSec))",
                        "Physical NIC \(snap.netInterfaceName) throughput (excludes utun/lo)\nDown: \(ByteRateFormatter.popoverFull(snap.netDownBytesPerSec))\nUp: \(ByteRateFormatter.popoverFull(snap.netUpBytesPerSec))"
                    ))

                    telemetryTile(
                        title: L10n.text("磁盘读写", "Disk I/O"),
                        badge: "NVMe",
                        primaryHistory: snap.diskWriteHistory,
                        secondaryHistory: snap.diskReadHistory,
                        primaryColor: .orange,
                        secondaryColor: .blue,
                        minScale: 256 * 1024,
                        row1Symbol: "R",
                        row1Value: ByteRateFormatter.popoverFull(snap.diskReadBytesPerSec),
                        row1Active: snap.diskReadBytesPerSec >= 50_000,
                        row1Color: .blue,
                        row2Symbol: "W",
                        row2Value: ByteRateFormatter.popoverFull(snap.diskWriteBytesPerSec),
                        row2Active: snap.diskWriteBytesPerSec >= 50_000,
                        row2Color: .orange
                    )
                    .help(L10n.text(
                        "块存储设备实时读写吞吐（IOKit）\n读取：\(ByteRateFormatter.popoverFull(snap.diskReadBytesPerSec))\n写入：\(ByteRateFormatter.popoverFull(snap.diskWriteBytesPerSec))",
                        "Block storage live I/O (IOKit)\nRead: \(ByteRateFormatter.popoverFull(snap.diskReadBytesPerSec))\nWrite: \(ByteRateFormatter.popoverFull(snap.diskWriteBytesPerSec))"
                    ))
                }

                Divider()
                    .opacity(0.45)

                HStack(spacing: 8) {
                    if let diskPct = snap.diskUsedPercent, let avail = snap.diskAvail {
                        Text(L10n.text("磁盘 \(diskPct)%（余 \(avail)）", "Disk \(diskPct)% (\(avail) free)"))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(diskPct >= 90 ? Color.orange : Color.secondary)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Swap")
                            .foregroundStyle(.secondary)
                        Text(snap.swapUsedGBText)
                            .fontWeight(.semibold)
                            .foregroundStyle(swapColor(snap: snap))
                        if snap.memoryPressure != .normal {
                            Text("· \(snap.memoryPressure.localizedLabel)")
                                .foregroundStyle(snap.memoryPressure == .critical ? Color.red : Color.orange)
                        }
                    }
                    .font(.system(size: 10).monospacedDigit())
                    .help(memTooltip(snap: snap))
                }
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(L10n.text("正在采集本机状态…", "Sampling local Mac…"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func cpuRow(snap: LocalSystemSnapshot) -> some View {
        let total = snap.cpuTotalPercent
        let primaryColor = meterColor(percent: total, base: .green)
        let segments: [HtopBarSegment] = [
            HtopBarSegment(percent: snap.cpuUserPercent, color: primaryColor, minOneTick: total > 0),
            HtopBarSegment(percent: snap.cpuSysPercent, color: .red, minOneTick: false),
        ]
        let pctText = total < 10 ? String(format: "%.1f%%", total) : "\(Int(total.rounded()))%"
        let loadSuffix = snap.load1.map { String(format: " · %.1f", $0) } ?? ""

        HStack(spacing: 6) {
            Text("CPU")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            HtopSegmentedBar(segments: segments)

            HStack(spacing: 0) {
                Text(pctText)
                    .fontWeight(.semibold)
                    .foregroundStyle(primaryColor)
                if !loadSuffix.isEmpty {
                    Text(loadSuffix)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
            .lineLimit(1)
            .frame(width: 98, alignment: .trailing)
        }
        .help(cpuTooltip(snap: snap))
    }

    @ViewBuilder
    private func memRow(snap: LocalSystemSnapshot) -> some View {
        let pct = Double(snap.memPercent)
        let primaryColor: Color = {
            if snap.memoryPressure == .critical || pct >= 88 { return .red }
            if snap.memoryPressure == .warning || pct >= 70 { return .orange }
            return .green
        }()

        HStack(spacing: 6) {
            Text("Mem")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            HtopSegmentedBar(
                segments: [
                    HtopBarSegment(percent: pct, color: primaryColor, minOneTick: pct > 0),
                ]
            )

            HStack(spacing: 5) {
                Text("\(snap.memPercent)%")
                    .fontWeight(.semibold)
                    .foregroundStyle(primaryColor)
                Text("\(LocalSystemSnapshot.formatGBShort(snap.memUsedBytes))/\(snap.memTotalGBText)G")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
            .lineLimit(1)
            .frame(width: 98, alignment: .trailing)
        }
        .help(memTooltip(snap: snap))
    }

    @ViewBuilder
    private func telemetryTile(
        title: String,
        badge: String,
        primaryHistory: [Double],
        secondaryHistory: [Double],
        primaryColor: Color,
        secondaryColor: Color,
        minScale: Double,
        row1Symbol: String,
        row1Value: String,
        row1Active: Bool,
        row1Color: Color,
        row2Symbol: String,
        row2Value: String,
        row2Active: Bool,
        row2Color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(badge)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            DualSparklineView(
                primary: primaryHistory,
                secondary: secondaryHistory,
                primaryColor: primaryColor,
                secondaryColor: secondaryColor,
                minScale: minScale
            )

            VStack(spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(row1Symbol)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(row1Active ? row1Color : .secondary)
                    Spacer()
                    Text(row1Value)
                        .font(.system(size: 10, weight: row1Active ? .semibold : .regular, design: .monospaced).monospacedDigit())
                        .foregroundStyle(row1Active ? .primary : .secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    Text(row2Symbol)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(row2Active ? row2Color : .secondary)
                    Spacer()
                    Text(row2Value)
                        .font(.system(size: 10, weight: row2Active ? .semibold : .regular, design: .monospaced).monospacedDigit())
                        .foregroundStyle(row2Active ? .primary : .secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.045))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func meterColor(percent: Double, base: Color) -> Color {
        if percent >= 88 { return .red }
        if percent >= 70 { return .orange }
        return base
    }

    private func swapColor(snap: LocalSystemSnapshot) -> Color {
        if snap.memoryPressure == .critical { return .red }
        if snap.memoryPressure == .warning || snap.swapUsedBytes >= 2 * 1_073_741_824 { return .orange }
        return .primary
    }

    private func cpuTooltip(snap: LocalSystemSnapshot) -> String {
        var parts = [
            L10n.text(
                String(format: "用户态 %.1f%% · 内核态 %.1f%%", snap.cpuUserPercent, snap.cpuSysPercent),
                String(format: "User %.1f%% · System %.1f%%", snap.cpuUserPercent, snap.cpuSysPercent)
            ),
        ]
        if let l1 = snap.load1, let l5 = snap.load5, let l15 = snap.load15 {
            parts.append(L10n.text(
                String(format: "负载 %.2f / %.2f / %.2f", l1, l5, l15),
                String(format: "Load %.2f / %.2f / %.2f", l1, l5, l15)
            ))
        }
        return parts.joined(separator: "\n")
    }

    private func memTooltip(snap: LocalSystemSnapshot) -> String {
        let used = LocalSystemSnapshot.formatGB(snap.memUsedBytes)
        let app = LocalSystemSnapshot.formatGB(snap.memAppBytes)
        let wired = LocalSystemSnapshot.formatGB(snap.memWiredBytes)
        let comp = LocalSystemSnapshot.formatGB(snap.memCompressedBytes)
        return L10n.text(
            "已用内存：\(used) / \(snap.memTotalGBText) GB（\(snap.memPercent)%）\nApp \(app)G · 联动 \(wired)G · 压缩 \(comp)G\nSwap \(snap.swapUsedGBText) · 内存压力：\(snap.memoryPressure.localizedLabel)",
            "Memory Used: \(used) / \(snap.memTotalGBText) GB (\(snap.memPercent)%)\nApp \(app)G · Wired \(wired)G · Compressed \(comp)G\nSwap \(snap.swapUsedGBText) · Pressure: \(snap.memoryPressure.localizedLabel)"
        )
    }
}

private struct DualSparklineView: View {
    let primary: [Double]
    let secondary: [Double]
    let primaryColor: Color
    let secondaryColor: Color
    let minScale: Double

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 4, h > 4 else { return }

            // Subtle midline reference
            var midLine = Path()
            midLine.move(to: CGPoint(x: 0, y: h * 0.5))
            midLine.addLine(to: CGPoint(x: w, y: h * 0.5))
            context.stroke(
                midLine,
                with: .color(Color.primary.opacity(0.08)),
                style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])
            )

            let peak = max(primary.max() ?? 0, secondary.max() ?? 0, minScale)
            let count = max(primary.count, secondary.count)
            guard count >= 2 else {
                var base = Path()
                base.move(to: CGPoint(x: 0, y: h - 1.5))
                base.addLine(to: CGPoint(x: w, y: h - 1.5))
                context.stroke(base, with: .color(primaryColor.opacity(0.45)), lineWidth: 1.2)
                return
            }

            func points(for values: [Double]) -> [CGPoint] {
                let n = values.count
                guard n >= 2 else { return [] }
                let topPad: CGFloat = 2.5
                let bottomPad: CGFloat = 1.5
                let usableH = max(1, h - topPad - bottomPad)
                return values.enumerated().map { idx, val in
                    let x = w * CGFloat(idx) / CGFloat(n - 1)
                    let norm = max(0, min(1, val / peak))
                    let y = (h - bottomPad) - CGFloat(norm) * usableH
                    return CGPoint(x: x, y: y)
                }
            }

            let pPts = points(for: primary)
            if pPts.count >= 2 {
                var area = Path()
                area.move(to: CGPoint(x: pPts.first!.x, y: h))
                for pt in pPts { area.addLine(to: pt) }
                area.addLine(to: CGPoint(x: pPts.last!.x, y: h))
                area.closeSubpath()
                context.fill(area, with: .color(primaryColor.opacity(0.16)))
            }

            let sPts = points(for: secondary)
            if sPts.count >= 2 {
                var sPath = Path()
                sPath.move(to: sPts[0])
                for pt in sPts.dropFirst() { sPath.addLine(to: pt) }
                context.stroke(
                    sPath,
                    with: .color(secondaryColor.opacity(0.85)),
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round)
                )
            }

            if pPts.count >= 2 {
                var pPath = Path()
                pPath.move(to: pPts[0])
                for pt in pPts.dropFirst() { pPath.addLine(to: pt) }
                context.stroke(
                    pPath,
                    with: .color(primaryColor),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(height: 28)
    }
}

// MARK: - Provider Card

private struct ProviderCardView: View {
    let provider: ProviderItemConfig
    let snapshot: ProviderUsageSnapshot?
    let config: PulsarBarConfig
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(nsImage: IconLoader.menuBarIcon(named: provider.icon, height: 13))
                    .frame(width: 17, height: 17)
                Text(provider.name)
                    .font(.system(size: 12.5, weight: .semibold))
                if let plan = snapshot?.plan, !plan.isEmpty {
                    Text(plan.capitalized)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.14))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
                Spacer()
                if let updated = snapshot?.updatedAt {
                    Text(relativeTime(from: updated, now: now))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }

            if let snapshot, snapshot.hasData {
                let rows = buildQuotaRows(snapshot: snapshot)
                VStack(spacing: 5.5) {
                    ForEach(rows) { row in
                        QuotaBarRow(
                            title: row.title,
                            window: row.window,
                            config: config,
                            now: now
                        )
                    }
                }
                if let err = snapshot.error {
                    Text(L10n.text("上次刷新异常：\(err)", "Last refresh error: \(err)"))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            } else if let err = snapshot?.error {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(L10n.text("正在查询额度…", "Fetching quota…"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private struct QuotaRow: Identifiable {
        let id: String
        let title: String
        let window: RateWindowSnapshot
    }

    private func buildQuotaRows(snapshot: ProviderUsageSnapshot) -> [QuotaRow] {
        if !snapshot.extraWindows.isEmpty {
            return snapshot.extraWindows.map { item in
                QuotaRow(id: item.id, title: localizeWindowTitle(item.title), window: item.window)
            }
        }
        var rows: [QuotaRow] = []
        if let p = snapshot.primary {
            let label = p.windowMinutes == 300 ? L10n.text("5 小时会话", "5h Session") : localizeWindowTitle(snapshot.primaryLabel)
            rows.append(QuotaRow(id: "primary", title: label, window: p))
        }
        if let s = snapshot.secondary {
            let label = s.windowMinutes == 10080 ? L10n.text("每周额度", "Weekly") : localizeWindowTitle(snapshot.secondaryLabel)
            rows.append(QuotaRow(id: "secondary", title: label, window: s))
        }
        if let t = snapshot.tertiary {
            rows.append(QuotaRow(id: "tertiary", title: L10n.text("附加额度", "Extra"), window: t))
        }
        return rows
    }

    private func localizeWindowTitle(_ raw: String) -> String {
        switch raw {
        case "Gemini 5-hour": return L10n.text("Gemini 5 小时", "Gemini 5h")
        case "Gemini weekly": return L10n.text("Gemini 每周", "Gemini Weekly")
        case "Claude/GPT 5-hour": return L10n.text("Claude 5 小时", "Claude 5h")
        case "Claude/GPT weekly": return L10n.text("Claude 每周", "Claude Weekly")
        case "Session": return L10n.text("会话额度", "Session")
        case "Weekly": return L10n.text("每周额度", "Weekly")
        default: return raw
        }
    }
}

private struct QuotaBarRow: View {
    let title: String
    let window: RateWindowSnapshot
    let config: PulsarBarConfig
    let now: Date

    var body: some View {
        let displayed = window.displayPercent(showUsed: config.showUsedPercent)
        let rem = window.remainingPercent
        let countdown = TemplateEngine.formatCountdown(to: window.resetsAt, now: now)
        let barColor = colorForRemaining(rem)

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                if !countdown.isEmpty {
                    Text(L10n.text("\(countdown) 重置", "Resets in \(countdown)"))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("\(Int(displayed.rounded()))%\(config.showUsedPercent ? L10n.text(" 已用", " used") : "")")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(barColor)
                    .frame(minWidth: 34, alignment: .trailing)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.09))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(0, geo.size.width * CGFloat(displayed / 100.0)))
                }
            }
            .frame(height: 5)
        }
    }

    private func colorForRemaining(_ rem: Double) -> Color {
        if Int(rem.rounded()) <= config.criticalQuotaThreshold { return .red }
        if Int(rem.rounded()) <= config.lowQuotaThreshold { return .orange }
        return .green
    }
}

// MARK: - Mihomo VPN Card

private struct VPNCardView: View {
    let status: VPNStatusSnapshot?
    let isRestarting: Bool
    let actionError: String?
    let onRestart: () -> Void
    let onOpenTerminal: () -> Void

    private var isBusy: Bool {
        isRestarting || (status?.isTransitioning == true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                Text("Mihomo VPN")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                if let status, (status.isConnected || isBusy), let region = status.region {
                    BadgePill(text: region.uppercased(), color: .blue)
                }

                BadgePill(text: "Mac", icon: "laptopcomputer", color: .secondary)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Button(action: onRestart) {
                        ZStack {
                            Text(L10n.text("重启", "Restart"))
                                .opacity(isBusy ? 0 : 1)
                            if isBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.65)
                                    .frame(width: 10, height: 10)
                            }
                        }
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(isBusy)
                    .help(isBusy
                        ? L10n.text("正在重启并扫描当前地区最优节点…", "Restarting and scanning fastest node…")
                        : L10n.text("重启 VPN 并重新扫描当前地区最优节点", "Restart VPN and rescan fastest node"))

                    Button(L10n.text("打开 vpn", "Open vpn"), action: onOpenTerminal)
                        .font(.system(size: 10.5))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .fixedSize(horizontal: true, vertical: false)
                        .help(L10n.text("优先在 iTerm2 中打开 vpn 交互面板（未安装时使用终端）", "Open interactive vpn console in iTerm2 (falls back to Terminal)"))
                }
            }

            if isBusy {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                        .frame(width: 12, height: 12)
                    Text(status?.isTransitioning == true ? (status?.localizedStatusText ?? L10n.text("正在重启并重扫节点…", "Restarting & scanning nodes…")) : L10n.text("正在重启并重扫节点…", "Restarting & scanning nodes…"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let status, status.isConnected {
                HStack(spacing: 6) {
                    Text(status.shortNodeName)
                        .font(.system(size: 11))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(status.selectedNode ?? "")
                    Spacer()
                    if let ms = status.effectiveLatencyMs {
                        Text("\(ms) ms")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(ms < 300 ? .green : (ms < 800 ? .orange : .red))
                    }
                }

                HStack(spacing: 10) {
                    Label(
                        status.systemProxy ? L10n.text("系统代理 开", "Proxy On") : L10n.text("系统代理 关", "Proxy Off"),
                        systemImage: "globe"
                    )
                        .font(.system(size: 10))
                        .foregroundStyle(status.systemProxy ? Color.secondary : Color.orange)
                    if status.isHealthPending {
                        Label(L10n.text("链路检测中", "Checking"), systemImage: "clock")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.secondary)
                    } else {
                        Label(
                            status.isHealthy ? L10n.text("链路健康", "Healthy") : L10n.text("检测异常", "Unhealthy"),
                            systemImage: status.isHealthy ? "checkmark.circle" : "exclamationmark.circle"
                        )
                            .font(.system(size: 10))
                            .foregroundStyle(status.isHealthy ? Color.secondary : Color.orange)
                    }
                    Spacer()
                }
            } else {
                Text(status?.localizedStatusText ?? L10n.text("未连接（后台未运行）", "Disconnected (daemon stopped)"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let actionError, !actionError.isEmpty {
                Text(L10n.text("重启失败：\(actionError)", "Restart failed: \(actionError)"))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var dotColor: Color {
        if isBusy { return .yellow }
        guard let status else { return .gray }
        if status.isConnected {
            if status.isHealthPending { return .yellow }
            return status.isHealthy ? .green : .orange
        }
        return status.isRunning ? .yellow : .gray
    }
}

// MARK: - Remote Server Mihomo VPN Card

private struct RemoteVPNCardView: View {
    let server: ServerItemConfig
    let serverStatus: ServerStatusSnapshot?
    let isRestarting: Bool
    let actionError: String?
    let onRestart: () -> Void
    let onOpenTerminal: () -> Void

    private var vpn: RemoteVPNStatusSnapshot? {
        serverStatus?.remoteVPN
    }

    private var canRestart: Bool {
        !isRestarting && serverStatus?.isOnline == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                Text("Mihomo VPN")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                if let vpn, (vpn.isActive || isRestarting), let region = vpn.region {
                    BadgePill(text: region.uppercased(), color: .blue)
                }

                BadgePill(text: server.name, icon: "server.rack", color: .purple)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Button(action: onRestart) {
                        ZStack {
                            Text(L10n.text("重启", "Restart"))
                                .opacity(isRestarting ? 0 : 1)
                            if isRestarting {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.65)
                                    .frame(width: 10, height: 10)
                            }
                        }
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(!canRestart)
                    .help(isRestarting
                        ? L10n.text("正在重启并扫描当前地区最优节点…", "Restarting and scanning fastest node…")
                        : L10n.text("重启远程 VPN 并重新扫描当前地区最优节点", "Restart remote VPN and rescan fastest node"))

                    Button(L10n.text("打开 vpn", "Open vpn"), action: onOpenTerminal)
                        .font(.system(size: 10.5))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .fixedSize(horizontal: true, vertical: false)
                        .help(L10n.text("优先在 iTerm2 中通过 SSH 打开远程 vpn 交互面板（未安装时使用终端）", "Open remote vpn console over SSH in iTerm2 (falls back to Terminal)"))
                }
            }

            if isRestarting {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                        .frame(width: 12, height: 12)
                    Text(L10n.text("正在重启并重扫节点…", "Restarting & scanning nodes…"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let serverStatus, !serverStatus.isOnline {
                Text(L10n.text("服务器离线（\(serverStatus.error ?? "不可达")）", "Server offline (\(serverStatus.error ?? "unreachable"))"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let vpn {
                if vpn.isActive {
                    HStack(spacing: 6) {
                        Text(vpn.shortNodeName)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(vpn.selectedNode ?? "")
                        Spacer()
                        if let ms = vpn.latencyMs, ms > 0 {
                            Text("\(ms) ms")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(ms < 300 ? .green : (ms < 800 ? .orange : .red))
                        }
                    }

                    HStack(spacing: 10) {
                        Label(
                            vpn.autoEnabled
                                ? (vpn.paused ? L10n.text("自动守护 已暂停", "Auto Paused") : L10n.text("自动守护 开", "Auto On"))
                                : L10n.text("自动守护 关", "Auto Off"),
                            systemImage: "shield"
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(vpn.paused ? Color.orange : Color.secondary)

                        Label(
                            vpn.isHealthy ? L10n.text("链路健康", "Healthy") : L10n.text("检测异常", "Unhealthy"),
                            systemImage: vpn.isHealthy ? "checkmark.circle" : "exclamationmark.circle"
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(vpn.isHealthy ? Color.secondary : Color.orange)
                        Spacer()
                    }
                } else {
                    Text(vpn.manualStop
                        ? L10n.text("已手动停止（mihomo.service 未运行）", "Stopped manually (mihomo.service inactive)")
                        : L10n.text("未连接（mihomo.service 未运行）", "Disconnected (mihomo.service inactive)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L10n.text("正在查询远程 VPN 状态…", "Querying remote VPN…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let actionError, !actionError.isEmpty {
                Text(L10n.text("重启失败：\(actionError)", "Restart failed: \(actionError)"))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var dotColor: Color {
        if isRestarting { return .yellow }
        guard let serverStatus, serverStatus.isOnline, let vpn else { return .gray }
        if vpn.isActive {
            return vpn.isHealthy ? .green : .orange
        }
        return .gray
    }
}

// MARK: - Server Card (Classic htop Style)

private struct ServerCardView: View {
    let server: ServerItemConfig
    let status: ServerStatusSnapshot?
    let isLiveStreaming: Bool
    let onOpenSSH: () -> Void

    @State private var isGPUExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(status?.isOnline == true ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                    .help(isLiveStreaming
                        ? L10n.text("面板打开中：每秒实时刷新（关闭后恢复每分钟刷新）", "Popover open: 1s live stream (reverts to 60s when closed)")
                        : L10n.text("后台每分钟刷新（打开面板后自动切换每秒刷新）", "Background 60s refresh (switches to 1s live when opened)"))
                Text(server.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if let meta = headerMeta {
                    Text(meta)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Button("SSH", action: onOpenSSH)
                    .font(.system(size: 10.5))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if let status, status.isOnline {
                VStack(alignment: .leading, spacing: 5) {
                    cpuRow(status: status)

                    if !status.gpus.isEmpty {
                        gpuRow(status: status)
                    }

                    memRow(status: status)
                }

                if status.diskUsedPercent != nil || status.userProcessCount != nil {
                    Divider()
                        .opacity(0.45)

                    HStack(spacing: 8) {
                        if let diskPct = status.diskUsedPercent, let avail = status.diskAvail {
                            Text(L10n.text("磁盘 \(diskPct)%（余 \(avail)）", "Disk \(diskPct)% (\(avail) free)"))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(diskPct >= 90 ? Color.orange : Color.secondary)
                        }
                        Spacer()
                        if let procs = status.userProcessCount {
                            HStack(spacing: 3) {
                                Text(L10n.text("我的进程", "My Procs"))
                                    .foregroundStyle(.secondary)
                                Text("\(procs)")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                            }
                            .font(.system(size: 10).monospacedDigit())
                        }
                    }
                }
            } else {
                Text(status?.error ?? L10n.text("正在连接…", "Connecting…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var headerMeta: String? {
        guard let status, status.isOnline else { return nil }
        var parts: [String] = []
        if let cores = status.cores {
            parts.append(L10n.text("\(cores) 核", "\(cores) Cores"))
        }
        if let gpuSummary = status.gpuHeaderSummary {
            parts.append(gpuSummary)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func cpuRow(status: ServerStatusSnapshot) -> some View {
        let total = status.cpuTotalPercent ?? 0
        let userPct = status.cpuUserPercent ?? total
        let sysPct = status.cpuSysPercent ?? 0
        let primaryColor = meterColor(percent: total, base: .green)

        let segments: [HtopBarSegment] = [
            HtopBarSegment(percent: userPct, color: primaryColor, minOneTick: total > 0),
            HtopBarSegment(percent: sysPct, color: .red, minOneTick: false),
        ]

        let pctText = total < 10 ? String(format: "%.1f%%", total) : "\(Int(total.rounded()))%"
        let loadSuffix = status.load1.map { String(format: " · %.1f", $0) } ?? ""

        HStack(spacing: 6) {
            Text("CPU")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            HtopSegmentedBar(segments: segments)

            HStack(spacing: 0) {
                Text(pctText)
                    .fontWeight(.semibold)
                    .foregroundStyle(primaryColor)
                if !loadSuffix.isEmpty {
                    Text(loadSuffix)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
            .lineLimit(1)
            .frame(width: 98, alignment: .trailing)
        }
        .help(cpuTooltip(status: status))
    }

    @ViewBuilder
    private func gpuRow(status: ServerStatusSnapshot) -> some View {
        let avgUtil = status.gpuAverageUtilization ?? 0
        let primaryColor = meterColor(percent: avgUtil, base: .cyan)
        let usedText = GPUDeviceSnapshot.formatGB(status.gpuTotalMemoryUsedMB)
        let totalText = GPUDeviceSnapshot.formatGB(status.gpuTotalMemoryTotalMB)
        let isMulti = status.gpus.count > 1

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("GPU")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, alignment: .leading)

                HtopSegmentedBar(
                    segments: [
                        HtopBarSegment(percent: avgUtil, color: primaryColor, minOneTick: avgUtil > 0),
                    ]
                )

                HStack(spacing: 4) {
                    Text("\(Int(avgUtil.rounded()))%")
                        .fontWeight(.semibold)
                        .foregroundStyle(primaryColor)
                    Text("\(usedText)/\(totalText)G")
                        .foregroundStyle(.secondary)
                    if isMulti {
                        Image(systemName: isGPUExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
                .lineLimit(1)
                .frame(width: 98, alignment: .trailing)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isMulti {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isGPUExpanded.toggle()
                    }
                }
            }
            .help(gpuTooltip(gpus: status.gpus))

            if isMulti && isGPUExpanded {
                VStack(alignment: .leading, spacing: 3.5) {
                    ForEach(status.gpus) { gpu in
                        let c = meterColor(percent: gpu.utilizationPercent, base: .cyan)
                        HStack(spacing: 6) {
                            Text("#\(gpu.index)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, alignment: .trailing)

                            HtopSegmentedBar(
                                segments: [
                                    HtopBarSegment(
                                        percent: gpu.utilizationPercent,
                                        color: c,
                                        minOneTick: gpu.utilizationPercent > 0
                                    ),
                                ],
                                barHeight: 10
                            )

                            HStack(spacing: 4) {
                                Text("\(Int(gpu.utilizationPercent.rounded()))%")
                                    .fontWeight(.medium)
                                    .foregroundStyle(c)
                                Text("\(gpu.memoryUsedGBText)/\(gpu.memoryTotalGBText)G")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.system(size: 9.5, design: .monospaced).monospacedDigit())
                            .lineLimit(1)
                            .frame(width: 98, alignment: .trailing)
                        }
                        .help(singleGPUTooltip(gpu: gpu))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func memRow(status: ServerStatusSnapshot) -> some View {
        let pct = Double(status.memPercent ?? 0)
        let primaryColor = meterColor(percent: pct, base: .green)

        HStack(spacing: 6) {
            Text("Mem")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .leading)

            HtopSegmentedBar(
                segments: [
                    HtopBarSegment(percent: pct, color: primaryColor, minOneTick: pct > 0),
                ]
            )

            HStack(spacing: 5) {
                Text("\(Int(pct.rounded()))%")
                    .fontWeight(.semibold)
                    .foregroundStyle(primaryColor)
                Text("\(status.memUsedGB)/\(status.memTotalGB)G")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
            .lineLimit(1)
            .frame(width: 98, alignment: .trailing)
        }
        .help(L10n.text(
            "实际已用内存：\(status.memUsedGB) / \(status.memTotalGB) GB（\(Int(pct.rounded()))%）",
            "Memory Used: \(status.memUsedGB) / \(status.memTotalGB) GB (\(Int(pct.rounded()))%)"
        ))
    }

    private func meterColor(percent: Double, base: Color) -> Color {
        if percent >= 88 { return .red }
        if percent >= 70 { return .orange }
        return base
    }

    private func cpuTooltip(status: ServerStatusSnapshot) -> String {
        var parts: [String] = []
        if let u = status.cpuUserPercent, let s = status.cpuSysPercent {
            parts.append(L10n.text(
                String(format: "用户态 %.1f%% · 内核态 %.1f%%", u, s),
                String(format: "User %.1f%% · System %.1f%%", u, s)
            ))
        }
        if let l1 = status.load1, let l5 = status.load5, let l15 = status.load15 {
            parts.append(L10n.text(
                String(format: "负载 %.2f / %.2f / %.2f", l1, l5, l15),
                String(format: "Load %.2f / %.2f / %.2f", l1, l5, l15)
            ))
        }
        return parts.joined(separator: "\n")
    }

    private func gpuTooltip(gpus: [GPUDeviceSnapshot]) -> String {
        gpus.map { singleGPUTooltip(gpu: $0) }.joined(separator: "\n")
    }

    private func singleGPUTooltip(gpu: GPUDeviceSnapshot) -> String {
        let tempPart = gpu.temperatureC.map { " · \($0)°C" } ?? ""
        return L10n.text(
            "GPU #\(gpu.index) (\(gpu.shortName)): 算力 \(Int(gpu.utilizationPercent.rounded()))% · 显存 \(gpu.memoryUsedGBText)/\(gpu.memoryTotalGBText) GB\(tempPart)",
            "GPU #\(gpu.index) (\(gpu.shortName)): Util \(Int(gpu.utilizationPercent.rounded()))% · VRAM \(gpu.memoryUsedGBText)/\(gpu.memoryTotalGBText) GB\(tempPart)"
        )
    }
}

private struct HtopBarSegment {
    let percent: Double
    let color: Color
    let minOneTick: Bool
}

private struct HtopSegmentedBar: View {
    let segments: [HtopBarSegment]
    var barHeight: CGFloat = 13

    var body: some View {
        Canvas { context, size in
            let tickW: CGFloat = 2.5
            let gap: CGFloat = 1.5
            let step = tickW + gap
            let count = max(8, Int(floor((size.width + gap) / step)))
            guard count > 0 else { return }

            let usedWidth = CGFloat(count) * tickW + CGFloat(count - 1) * gap
            let startX = (size.width - usedWidth) / 2.0

            var filledColors: [Color] = []
            filledColors.reserveCapacity(count)

            for seg in segments {
                guard seg.percent > 0 else { continue }
                let rawTicks = Int((seg.percent / 100.0 * Double(count)).rounded())
                let ticks = seg.minOneTick ? max(1, rawTicks) : rawTicks
                for _ in 0..<ticks {
                    if filledColors.count >= count { break }
                    filledColors.append(seg.color)
                }
            }

            let emptyColor = Color.primary.opacity(0.14)
            for i in 0..<count {
                let x = startX + CGFloat(i) * step
                let rect = CGRect(x: x, y: 0, width: tickW, height: size.height)
                let path = Path(roundedRect: rect, cornerRadius: 0.75)
                let fill = i < filledColors.count ? filledColors[i] : emptyColor
                context.fill(path, with: .color(fill))
            }
        }
        .frame(height: max(5, barHeight - 4))
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.06))
        .overlay(
            RoundedRectangle(cornerRadius: 3.5)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 3.5))
    }
}

private struct BadgePill: View {
    let text: String
    var icon: String? = nil
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(color.opacity(0.14))
        .foregroundStyle(color)
        .clipShape(Capsule())
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct PopoverCopyrightBar: View {
    let lang: ResolvedLanguage

    private static let appVersion: String = {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2.0"
    }()

    private static let homepageURL = URL(string: "https://astro-zhurui.github.io")!
    private static let repoURL = URL(string: "https://github.com/astro-zhurui/PulsarBar")!

    var body: some View {
        HStack(spacing: 4) {
            Text("PulsarBar v\(Self.appVersion)")
                .font(.system(size: 9.5, weight: .regular).monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.45))

            Spacer()

            HoverLinkText(
                title: "© 2026 Rui Zhu",
                helpText: L10n.text("访问作者主页 (astro-zhurui.github.io)", "Visit author homepage (astro-zhurui.github.io)", in: lang)
            ) {
                NSWorkspace.shared.open(Self.homepageURL)
            }

            Text("·")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.primary.opacity(0.30))

            HoverLinkText(
                title: "GitHub",
                helpText: L10n.text("打开 PulsarBar 开源仓库", "Open PulsarBar on GitHub", in: lang)
            ) {
                NSWorkspace.shared.open(Self.repoURL)
            }
        }
        .padding(.top, 1)
    }
}

private struct HoverLinkText: View {
    let title: String
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(isHovering ? Color.primary.opacity(0.85) : Color.primary.opacity(0.48))
                .underline(isHovering, color: Color.primary.opacity(0.45))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering && !isHovering {
                isHovering = true
                NSCursor.pointingHand.push()
            } else if !hovering && isHovering {
                isHovering = false
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHovering {
                isHovering = false
                NSCursor.pop()
            }
        }
        .help(helpText)
    }
}

private struct RefreshIntervalButton: View {
    let intervalText: String
    let isRefreshing: Bool
    let isLive: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.62)
                        .frame(width: 11, height: 11)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                HStack(spacing: 3) {
                    if isLive {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 5, height: 5)
                    }
                    Text(intervalText)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(isLive ? .primary : .secondary)
                }
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(isHovering ? Color.primary.opacity(0.14) : Color.primary.opacity(0.08))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isLive ? Color.green.opacity(0.35) : Color.primary.opacity(0.10),
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isHovering = $0 }
        .help(helpText)
    }
}

private func formatRefreshInterval(_ seconds: Int) -> String {
    let clamped = max(1, seconds)
    if clamped < 60 {
        return "\(clamped)s"
    }
    let minutes = clamped / 60
    let rem = clamped % 60
    return rem == 0 ? "\(minutes)m" : "\(minutes)m\(rem)s"
}

private func formatRefreshIntervalLong(_ seconds: Int, in lang: ResolvedLanguage) -> String {
    let clamped = max(1, seconds)
    if clamped < 60 {
        return L10n.text("\(clamped) 秒", "\(clamped)s", in: lang)
    }
    let minutes = clamped / 60
    let rem = clamped % 60
    if rem == 0 {
        return L10n.text("\(minutes) 分钟", "\(minutes)m", in: lang)
    }
    return L10n.text("\(minutes) 分 \(rem) 秒", "\(minutes)m\(rem)s", in: lang)
}

private func relativeTime(from date: Date, now: Date) -> String {
    let sec = max(0, Int(now.timeIntervalSince(date)))
    if sec < 60 { return L10n.text("刚刚", "Just now") }
    let min = sec / 60
    if min < 60 { return L10n.text("\(min) 分钟前", "\(min)m ago") }
    let hr = min / 60
    return L10n.text("\(hr) 小时前", "\(hr)h ago")
}
