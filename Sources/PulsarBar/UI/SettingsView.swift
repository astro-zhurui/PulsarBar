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

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                generalTab
                    .tabItem { Label("常规与布局", systemImage: "slider.horizontal.3") }

                providersTab
                    .tabItem { Label("AI 提供商", systemImage: "cpu") }

                if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                    personalTab
                        .tabItem { Label("VPN 与服务器", systemImage: "server.rack") }
                }

                configTab
                    .tabItem { Label("配置文件与变量", systemImage: "doc.text") }
            }
            .padding(.top, 8)

            Divider()

            HStack {
                if savedFlash {
                    Label("已保存并实时生效", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.green)
                }
                Spacer()
                Button("放弃更改") {
                    draft = store.config
                }
                .disabled(draft == store.config)

                Button("保存并应用") {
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
        .frame(width: 600, height: 520)
        .onChange(of: store.config) { _, newValue in
            draft = newValue
        }
    }

    // MARK: - Tab 1: General

    private var generalTab: some View {
        Form {
            Section("菜单栏模式") {
                Picker("显示形态", selection: $draft.displayMode) {
                    ForEach(DisplayMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if draft.displayMode == .merged {
                    Picker("合并视觉样式", selection: $draft.compactStyle) {
                        ForEach(CompactStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }

                    if draft.compactStyle == .customTemplate {
                        TextField("合并模式模板", text: $draft.mergedFormat)
                            .font(.system(.body, design: .monospaced))
                        HStack {
                            Text("实时预览：")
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

            Section("本机与系统菜单栏") {
                Toggle("启用本机 Mac 监控（CPU / 内存 / 实时网速 / 磁盘读写）", isOn: $draft.localSystem.enabled)
                Toggle("拆分为独立「系统与服务器」菜单栏（与 AI 用量分栏）", isOn: $draft.localSystem.separateMenuBar)
                Toggle("在菜单栏常驻显示本机状态", isOn: $draft.localSystem.showInMenuBar)
                    .disabled(!draft.localSystem.enabled || !draft.localSystem.separateMenuBar)

                if draft.localSystem.enabled && draft.localSystem.separateMenuBar && draft.localSystem.showInMenuBar {
                    Picker("系统栏显示形态", selection: $draft.localSystem.menuBarStyle) {
                        ForEach(SystemMenuBarStyle.allCases, id: \.self) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    Stepper(
                        "本机后台刷新间隔：\(draft.localSystem.refreshIntervalSeconds) 秒（展开面板自动 1 秒）",
                        value: $draft.localSystem.refreshIntervalSeconds,
                        in: 1...10,
                        step: 1
                    )
                }
            }

            Section("文字与数值") {
                Toggle("显示已用百分比（关闭则显示剩余百分比）", isOn: $draft.showUsedPercent)
                Toggle("使用等宽数字（防止数字跳动）", isOn: $draft.monospacedDigits)
                HStack {
                    Text("菜单栏字号：\(Int(draft.fontSize)) pt")
                    Slider(value: $draft.fontSize, in: 10...15, step: 1)
                }
                Stepper("低额度橙色预警阈值：\(draft.lowQuotaThreshold)%", value: $draft.lowQuotaThreshold, in: 5...50, step: 5)
                Stepper("极低红色预警阈值：\(draft.criticalQuotaThreshold)%", value: $draft.criticalQuotaThreshold, in: 0...25, step: 5)
            }

            Section("刷新频率与启动") {
                Stepper("AI 额度刷新间隔：\(draft.refreshIntervalSeconds) 秒", value: $draft.refreshIntervalSeconds, in: 60...900, step: 30)
                if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                    Stepper("VPN 状态刷新间隔：\(draft.vpnRefreshIntervalSeconds) 秒", value: $draft.vpnRefreshIntervalSeconds, in: 5...120, step: 5)
                    Stepper("服务器状态刷新间隔：\(draft.serverRefreshIntervalSeconds) 秒", value: $draft.serverRefreshIntervalSeconds, in: 15...600, step: 15)
                }
                Toggle(
                    "登录时自动启动 PulsarBar",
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
                            Toggle("启用", isOn: $item.enabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Toggle("显示在菜单栏", isOn: $item.showInMenuBar)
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
                            Text("独立模板").font(.caption).foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
                            TextField("{gemini_5h}% {gemini_w}%", text: $item.format)
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            Text("预览：" + TemplateEngine.renderProvider(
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
                            Text("合并片段").font(.caption).foregroundStyle(.secondary).frame(width: 58, alignment: .leading)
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
                    Text("添加 CodexBar 支持的 AI 提供商")
                        .font(.subheadline.weight(.semibold))
                    HStack {
                        Menu("常用预设") {
                            ForEach(Self.presetProviders, id: \.id) { preset in
                                Button("\(preset.name) (\(preset.id))") {
                                    newProviderId = preset.id
                                    newProviderName = preset.name
                                }
                            }
                        }
                        TextField("Provider ID (如 claude)", text: $newProviderId)
                            .textFieldStyle(.roundedBorder)
                        TextField("显示名称", text: $newProviderName)
                            .textFieldStyle(.roundedBorder)
                        Button("添加") {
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
                        Toggle("启用", isOn: $draft.vpn.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        Toggle("显示在菜单栏", isOn: $draft.vpn.showInMenuBar)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!draft.vpn.enabled)
                    }

                    HStack(spacing: 8) {
                        Text("独立模板").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                        TextField("{region_upper} {latency_ms}ms", text: $draft.vpn.format)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                        Text("预览：" + TemplateEngine.renderVPN(template: draft.vpn.format, status: store.vpnStatus))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                    HStack(spacing: 8) {
                        Text("合并片段").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                        TextField("{region_upper}", text: $draft.vpn.mergedSegment)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack(spacing: 8) {
                        Text("安装目录").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                        TextField("~/opt/mihomo-vpn", text: $draft.vpn.mihomoRoot)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 10) {
                    Text("SSH 服务器监控").font(.headline)

                    ForEach($draft.servers) { $srv in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(srv.name, systemImage: "server.rack")
                                    .font(.subheadline.weight(.semibold))
                                Text("(\(srv.sshHost))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Toggle("启用", isOn: $srv.enabled)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                Toggle("显示在菜单栏", isOn: $srv.showInMenuBar)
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
                                Text("独立模板").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                TextField("SRV {load1}", text: $srv.format)
                                    .font(.system(size: 12, design: .monospaced))
                                    .textFieldStyle(.roundedBorder)
                                Text("预览：" + TemplateEngine.renderServer(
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
                                Text("磁盘路径").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                TextField(
                                    "可选，如 /data",
                                    text: Binding(
                                        get: { srv.diskPath ?? "" },
                                        set: { srv.diskPath = $0.isEmpty ? nil : $0 }
                                    )
                                )
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                            }

                            HStack(spacing: 8) {
                                Text("远程 VPN").font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                TextField(
                                    "可选，如 /home/user/opt/mihomo-vpn",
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
                        TextField("新增 SSH Host 别名（来自 ~/.ssh/config）", text: $newServerHost)
                            .textFieldStyle(.roundedBorder)
                        Button("添加服务器") {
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
                    Text("配置文件路径（支持任意编辑器修改，保存后自动热重载）")
                        .font(.subheadline.weight(.semibold))
                    Text(ConfigStorage.configFileURL.path)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    HStack(spacing: 10) {
                        Button("在默认编辑器打开") { store.openConfigInEditor() }
                        Button("在 Finder 中显示") { store.revealConfigInFinder() }
                        Button("立即重新加载") {
                            store.reloadConfigFromDisk()
                            draft = store.config
                        }
                        Spacer()
                        Button("恢复默认配置", role: .destructive) {
                            store.resetDefaultConfig()
                            draft = store.config
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("模板变量速查")
                        .font(.subheadline.weight(.semibold))

                    variableGroup("Antigravity 专用变量", items: [
                        "{gemini_5h}", "{gemini_w}", "{claude_5h}", "{claude_w}",
                        "{gemini_5h_reset}", "{gemini_w_reset}", "{claude_5h_reset}", "{claude_w_reset}",
                    ])

                    variableGroup("通用 AI Provider 变量（Codex / Claude / Cursor 等）", items: [
                        "{session}", "{weekly}", "{primary}", "{secondary}",
                        "{session_reset}", "{weekly_reset}", "{plan}",
                    ])

                    if store.config.hasExtraModulesConfigured || draft.hasExtraModulesConfigured {
                        variableGroup("Mihomo VPN 变量", items: [
                            "{region_upper}", "{region}", "{node_short}", "{node}",
                            "{latency_ms}", "{proxy}", "{health_icon}",
                        ])

                        variableGroup("SSH 服务器变量", items: [
                            "{name}", "{load1}", "{load5}", "{cores}", "{cpu_pct}",
                            "{mem_used_gb}", "{mem_total_gb}", "{mem_pct}", "{disk_pct}", "{disk_avail}", "{my_procs}",
                        ])
                    }

                    variableGroup("合并模式 mergedFormat 变量", items: [
                        "{antigravity}", "{codex}", "（以及你配置的任意 provider id）",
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
