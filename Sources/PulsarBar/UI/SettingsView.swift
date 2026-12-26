// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: AppStore
    @State private var draft: PulsarBarConfig
    @State private var newProviderId: String = "claude"
    @State private var newProviderName: String = "Claude"
    @State private var newServerHost: String = ""
    @State private var savedFlash: Bool = false
    @State private var detectFeedback: String?

    private static let presetProviders: [(id: String, name: String, format: String)] = [
        ("antigravity", "Antigravity", "{gemini_5h}% {gemini_w}%"),
        ("codex", "Codex", "{session}% {session_reset}"),
        ("claude", "Claude", "{session}% {weekly}%"),
        ("cursor", "Cursor", "{weekly}%"),
        ("gemini", "Gemini", "{session}% {weekly}%"),
        ("copilot", "Copilot", "{primary}%"),
        ("deepseek", "DeepSeek", "{primary}%"),
        ("openrouter", "OpenRouter", "{primary}%"),
        ("kimi", "Kimi", "{primary}%"),
        ("minimax", "MiniMax", "{primary}%"),
    ]

    init(store: AppStore) {
        self.store = store
        self._draft = State(initialValue: store.config)
    }

    private var lang: ResolvedLanguage {
        draft.language.resolved
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, in: lang)
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                generalTab
                    .tabItem { Label(t("常规与布局", "General"), systemImage: "slider.horizontal.3") }

                providersTab
                    .tabItem { Label(t("AI 提供商", "AI Providers"), systemImage: "cpu") }

                if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                    personalTab
                        .tabItem { Label(t("VPN 与服务器", "VPN & Servers"), systemImage: "server.rack") }
                }

                configTab
                    .tabItem { Label(t("配置文件与变量", "Config & Variables"), systemImage: "doc.text") }
            }
            .padding(.top, 8)

            Divider()

            HStack {
                if savedFlash {
                    Label(t("已保存并实时生效", "Saved and applied"), systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.green)
                } else {
                    let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2.0"
                    HStack(spacing: 5) {
                        Text("PulsarBar v\(version)")
                            .monospacedDigit()
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("© 2026 Rui Zhu (MIT)")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(t("放弃更改", "Discard")) {
                    draft = store.config
                }
                .disabled(draft == store.config)

                Button(t("保存并应用", "Save & Apply")) {
                    let needsRefresh =
                        draft.providers.map(\.id) != store.config.providers.map(\.id) ||
                        draft.servers.map(\.id) != store.config.servers.map(\.id) ||
                        draft.vpn.enabled != store.config.vpn.enabled ||
                        draft.localSystem.enabled != store.config.localSystem.enabled
                    store.saveConfig(draft, triggerRefresh: needsRefresh)
                    savedFlash = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        savedFlash = false
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 600, height: 540)
        .onChange(of: store.config) { _, newValue in
            draft = newValue
        }
    }

    // MARK: - Tab 1: General

    private var generalTab: some View {
        Form {
            Section(t("语言 / Language", "Language / 语言")) {
                Picker(t("界面语言", "Interface Language"), selection: $draft.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { option in
                        Text(option.displayName(in: lang)).tag(option)
                    }
                }
            }

            Section(t("菜单栏模式", "Menu Bar Mode")) {
                Picker(t("显示形态", "Display Mode"), selection: $draft.displayMode) {
                    ForEach(DisplayMode.allCases, id: \.self) { mode in
                        Text(mode.displayName(in: lang)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if draft.displayMode == .merged {
                    Picker(t("合并视觉样式", "Compact Style"), selection: $draft.compactStyle) {
                        ForEach(CompactStyle.allCases, id: \.self) { style in
                            Text(style.displayName(in: lang)).tag(style)
                        }
                    }

                    if draft.compactStyle == .customTemplate {
                        TextField(t("合并模式模板", "Merged Template"), text: $draft.mergedFormat)
                            .font(.system(.body, design: .monospaced))
                        HStack {
                            Text(t("实时预览：", "Preview: "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(
                                TemplateEngine.renderMerged(
                                    config: draft,
                                    providers: store.providerSnapshots,
                                    vpn: store.vpnStatus,
                                    servers: store.serverSnapshots,
                                    now: store.now
                                )
                            )
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                        }
                    }
                }
            }

            Section(t("本机与系统菜单栏", "Local Mac & System Bar")) {
                Toggle(t("启用本机 Mac 监控（CPU / 内存 / 实时网速 / 磁盘读写）", "Enable local Mac monitor (CPU / Memory / Network / Disk I/O)"), isOn: $draft.localSystem.enabled)
                Toggle(t("拆分为独立「系统与服务器」菜单栏（与 AI 用量分栏）", "Use dedicated System & Server menu bar item"), isOn: $draft.localSystem.separateMenuBar)
                Toggle(t("在菜单栏常驻显示本机状态", "Show local Mac stats in menu bar"), isOn: $draft.localSystem.showInMenuBar)
                    .disabled(!draft.localSystem.enabled || !draft.localSystem.separateMenuBar)

                if draft.localSystem.enabled && draft.localSystem.separateMenuBar && draft.localSystem.showInMenuBar {
                    Picker(t("系统栏显示形态", "System Bar Layout"), selection: $draft.localSystem.menuBarStyle) {
                        ForEach(SystemMenuBarStyle.allCases, id: \.self) { style in
                            Text(style.displayName(in: lang)).tag(style)
                        }
                    }
                    Stepper(
                        t(
                            "本机后台刷新间隔：\(draft.localSystem.refreshIntervalSeconds) 秒（展开面板自动 1 秒）",
                            "Background refresh: \(draft.localSystem.refreshIntervalSeconds)s (1s live while popover is open)"
                        ),
                        value: $draft.localSystem.refreshIntervalSeconds,
                        in: 1...10,
                        step: 1
                    )
                }
            }

            Section(t("文字与数值", "Display & Thresholds")) {
                Toggle(t("显示已用百分比（关闭则显示剩余百分比）", "Show used percentage (off shows remaining)"), isOn: $draft.showUsedPercent)
                Toggle(t("使用等宽数字（防止数字跳动）", "Use monospaced digits (prevents layout jitter)"), isOn: $draft.monospacedDigits)
                HStack {
                    Text(t("菜单栏字号：\(Int(draft.fontSize)) pt", "Menu bar font size: \(Int(draft.fontSize)) pt"))
                    Slider(value: $draft.fontSize, in: 10...15, step: 1)
                }
                Stepper(t("低额度橙色预警阈值：\(draft.lowQuotaThreshold)%", "Low quota warning (orange): \(draft.lowQuotaThreshold)%"), value: $draft.lowQuotaThreshold, in: 5...50, step: 5)
                Stepper(t("极低红色预警阈值：\(draft.criticalQuotaThreshold)%", "Critical quota alert (red): \(draft.criticalQuotaThreshold)%"), value: $draft.criticalQuotaThreshold, in: 0...25, step: 5)
            }

            Section(t("刷新频率与启动", "Refresh & Startup")) {
                Stepper(t("AI 额度刷新间隔：\(draft.refreshIntervalSeconds) 秒", "AI quota refresh interval: \(draft.refreshIntervalSeconds)s"), value: $draft.refreshIntervalSeconds, in: 60...900, step: 30)
                if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                    Stepper(t("VPN 状态刷新间隔：\(draft.vpnRefreshIntervalSeconds) 秒", "VPN refresh interval: \(draft.vpnRefreshIntervalSeconds)s"), value: $draft.vpnRefreshIntervalSeconds, in: 5...120, step: 5)
                    Stepper(t("服务器状态刷新间隔：\(draft.serverRefreshIntervalSeconds) 秒", "Server refresh interval: \(draft.serverRefreshIntervalSeconds)s"), value: $draft.serverRefreshIntervalSeconds, in: 15...600, step: 15)
                }
                Toggle(
                    t("登录时自动启动 PulsarBar", "Launch PulsarBar at login"),
                    isOn: Binding(
                        get: { store.launchAtLogin },
                        set: { store.setLaunchAtLogin($0) }
                    )
                )
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab 2: Providers

    private var providersTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach($draft.providers) { $item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(nsImage: IconLoader.menuBarIcon(named: item.icon, height: 15))
                            Text(item.name)
                                .font(.headline)
                            Text("(\(item.id))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Toggle(t("启用", "Enabled"), isOn: $item.enabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Toggle(t("显示在菜单栏", "Menu Bar"), isOn: $item.showInMenuBar)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .disabled(!item.enabled)
                            Button(role: .destructive) {
                                draft.providers.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }

                        HStack(spacing: 8) {
                            Text(t("独立模板", "Format")).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                            TextField("{gemini_5h}% {gemini_w}%", text: $item.format)
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            Text(t("预览：", "Preview: ") + TemplateEngine.renderProvider(
                                template: item.format,
                                snapshot: store.providerSnapshots[item.id],
                                showUsed: draft.showUsedPercent,
                                now: store.now
                            ))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }

                        HStack(spacing: 8) {
                            Text(t("合并片段", "Segment")).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                            TextField("A:{gemini_5h}%", text: $item.mergedSegment)
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(t("添加 CodexBar 支持的 AI 提供商", "Add an AI Provider Supported by CodexBar"))
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            let detected = ProviderAutoDetector.detectInstalled()
                            let existingIds = Set(draft.providers.map { $0.id.lowercased() })
                            var added = 0
                            for item in detected where !existingIds.contains(item.id.lowercased()) {
                                var adjusted = item
                                let shownCount = draft.providers.filter { $0.enabled && $0.showInMenuBar }.count
                                adjusted.showInMenuBar = shownCount < 3
                                draft.providers.append(adjusted)
                                added += 1
                            }
                            if added > 0 {
                                detectFeedback = t("已自动发现并添加 \(added) 个本机工具（点击下方保存生效）", "Detected and added \(added) local tool(s) (click Save & Apply)")
                            } else if detected.isEmpty {
                                detectFeedback = t("未检测到已安装的受支持工具，请手动添加", "No supported tools detected locally. Add one manually.")
                            } else {
                                detectFeedback = t("检测到的本机工具已全部在列表中", "All detected local tools are already listed")
                            }
                        } label: {
                            Label(t("自动扫描本机工具", "Auto-Detect Installed"), systemImage: "sparkle.magnifyingglass")
                                .font(.system(size: 11.5))
                        }
                        .controlSize(.small)
                    }
                    if let detectFeedback {
                        Text(detectFeedback)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Menu(t("常用预设", "Presets")) {
                            ForEach(Self.presetProviders, id: \.id) { preset in
                                Button("\(preset.name) (\(preset.id))") {
                                    newProviderId = preset.id
                                    newProviderName = preset.name
                                }
                            }
                        }
                        TextField(t("Provider ID (如 claude)", "Provider ID (e.g. claude)"), text: $newProviderId)
                            .textFieldStyle(.roundedBorder)
                        TextField(t("显示名称", "Display Name"), text: $newProviderName)
                            .textFieldStyle(.roundedBorder)
                        Button(t("添加", "Add")) {
                            let cleanId = newProviderId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let cleanName = newProviderName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanId.isEmpty, !draft.providers.contains(where: { $0.id == cleanId }) else { return }
                            let presetFormat = Self.presetProviders.first(where: { $0.id == cleanId })?.format ?? "{primary}%"
                            draft.providers.append(
                                ProviderItemConfig(
                                    id: cleanId,
                                    name: cleanName.isEmpty ? cleanId.capitalized : cleanName,
                                    enabled: true,
                                    showInMenuBar: true,
                                    icon: cleanId,
                                    format: presetFormat
                                )
                            )
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Tab 3: VPN & Servers

    private var personalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Mihomo VPN", systemImage: "network")
                            .font(.headline)
                        Spacer()
                        Toggle(t("启用", "Enabled"), isOn: $draft.vpn.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        Toggle(t("显示在菜单栏", "Menu Bar"), isOn: $draft.vpn.showInMenuBar)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!draft.vpn.enabled)
                    }

                    HStack(spacing: 8) {
                        Text(t("独立模板", "Format")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                        TextField("{region_upper} {latency_ms}ms", text: $draft.vpn.format)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                        Text(t("预览：", "Preview: ") + TemplateEngine.renderVPN(template: draft.vpn.format, status: store.vpnStatus))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                    HStack(spacing: 8) {
                        Text(t("合并片段", "Segment")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                        TextField("{region_upper}", text: $draft.vpn.mergedSegment)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack(spacing: 8) {
                        Text(t("安装目录", "VPN Root")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                        TextField("~/opt/mihomo-vpn", text: $draft.vpn.mihomoRoot)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 10) {
                    Text(t("SSH 服务器监控", "SSH Server Monitoring")).font(.headline)

                    ForEach($draft.servers) { $srv in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(srv.name, systemImage: "server.rack")
                                    .font(.subheadline.weight(.semibold))
                                Text("(\(srv.sshHost))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Toggle(t("启用", "Enabled"), isOn: $srv.enabled)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                Toggle(t("显示在菜单栏", "Menu Bar"), isOn: $srv.showInMenuBar)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .disabled(!srv.enabled)
                                Button(role: .destructive) {
                                    draft.servers.removeAll { $0.id == srv.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }

                            HStack(spacing: 8) {
                                Text(t("独立模板", "Format")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                                TextField("SRV {load1}", text: $srv.format)
                                    .font(.system(size: 12, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                Text(t("预览：", "Preview: ") + TemplateEngine.renderServer(
                                    template: srv.format,
                                    status: store.serverSnapshots[srv.id],
                                    name: srv.name
                                ))
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }

                            HStack(spacing: 8) {
                                Text(t("磁盘路径", "Disk Path")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                                TextField(
                                    t("可选，如 /data", "Optional, e.g. /data"),
                                    text: Binding(
                                        get: { srv.diskPath ?? "" },
                                        set: { srv.diskPath = $0.isEmpty ? nil : $0 }
                                    )
                                )
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            }

                            HStack(spacing: 8) {
                                Text(t("远程 VPN", "Remote VPN")).font(.caption).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                                TextField(
                                    t("可选，如 /home/user/opt/mihomo-vpn", "Optional, e.g. /home/user/opt/mihomo-vpn"),
                                    text: Binding(
                                        get: { srv.mihomoRoot ?? "" },
                                        set: { srv.mihomoRoot = $0.isEmpty ? nil : $0 }
                                    )
                                )
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            }
                        }
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    HStack {
                        TextField(t("新增 SSH Host 别名（来自 ~/.ssh/config）", "Add SSH host alias (from ~/.ssh/config)"), text: $newServerHost)
                            .textFieldStyle(.roundedBorder)
                        Button(t("添加服务器", "Add Server")) {
                            let host = newServerHost.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !host.isEmpty else { return }
                            let id = host.lowercased()
                            guard !draft.servers.contains(where: { $0.id == id }) else { return }
                            draft.servers.append(
                                ServerItemConfig(
                                    id: id,
                                    name: host,
                                    sshHost: host,
                                    diskPath: nil,
                                    mihomoRoot: nil,
                                    enabled: true,
                                    showInMenuBar: false,
                                    format: "\(host) {mem_pct}%",
                                    mergedSegment: "\(host):{load1}"
                                )
                            )
                            newServerHost = ""
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Tab 4: Config & Reference

    private var configTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("配置文件路径（支持任意编辑器修改，保存后自动热重载）", "Configuration file (edit in any editor for instant hot reload)"))
                        .font(.subheadline.weight(.semibold))
                    Text(ConfigStorage.configFileURL.path)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 10) {
                        Button(t("在默认编辑器打开", "Open in Editor")) { store.openConfigInEditor() }
                        Button(t("在 Finder 中显示", "Reveal in Finder")) { store.revealConfigInFinder() }
                        Button(t("立即重新加载", "Reload Now")) {
                            store.reloadConfigFromDisk()
                            draft = store.config
                        }
                        Spacer()
                        Button(t("恢复默认配置", "Reset Defaults"), role: .destructive) {
                            store.resetDefaultConfig()
                            draft = store.config
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("模板变量速查", "Template Variables"))
                        .font(.subheadline.weight(.semibold))

                    variableGroup(t("Antigravity 专用变量", "Antigravity Variables"), items: [
                        "{gemini_5h}", "{gemini_w}", "{claude_5h}", "{claude_w}",
                        "{gemini_5h_reset}", "{gemini_w_reset}", "{claude_5h_reset}", "{claude_w_reset}",
                    ])

                    variableGroup(t("通用 AI Provider 变量（Codex / Claude / Cursor 等）", "Generic AI Provider Variables (Codex / Claude / Cursor, etc.)"), items: [
                        "{session}", "{weekly}", "{primary}", "{secondary}",
                        "{session_reset}", "{weekly_reset}", "{plan}",
                    ])

                    if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                        variableGroup(t("Mihomo VPN 变量", "Mihomo VPN Variables"), items: [
                            "{region_upper}", "{region}", "{node_short}", "{node}",
                            "{latency_ms}", "{proxy}", "{health_icon}",
                        ])

                        variableGroup(t("SSH 服务器变量", "SSH Server Variables"), items: [
                            "{name}", "{load1}", "{load5}", "{cores}", "{cpu_pct}",
                            "{mem_used_gb}", "{mem_total_gb}", "{mem_pct}", "{disk_pct}", "{disk_avail}", "{my_procs}",
                        ])
                    }

                    variableGroup(t("合并模式 mergedFormat 变量", "Merged Format Variables"), items: [
                        "{antigravity}", "{codex}", t("（以及你配置的任意 provider id）", "(plus any configured provider id)"),
                    ])
                }
            }
            .padding(14)
        }
    }

    private func variableGroup(_ title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(items.joined(separator: "  "))
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}
