// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

enum DisplayMode: String, Codable, CaseIterable, Sendable {
    case merged
    case separate

    var displayName: String {
        displayName(in: L10n.current)
    }

    func displayName(in lang: ResolvedLanguage) -> String {
        switch self {
        case .merged: return L10n.text("合并单图标", "Merged Single Item", in: lang)
        case .separate: return L10n.text("独立图标", "Separate Items", in: lang)
        }
    }
}

enum CompactStyle: String, Codable, CaseIterable, Sendable {
    case meterBars
    case stacked
    case rings
    case inlineCompact
    case customTemplate

    var displayName: String {
        displayName(in: L10n.current)
    }

    func displayName(in lang: ResolvedLanguage) -> String {
        switch self {
        case .meterBars: return L10n.text("5h 数字 + 底部细进度条", "5h Value + Bottom Meter Bar", in: lang)
        case .stacked: return L10n.text("双行紧凑堆叠", "Two-Row Compact Stack", in: lang)
        case .rings: return L10n.text("极简双环仪表", "Minimal Dual Rings", in: lang)
        case .inlineCompact: return L10n.text("单行精简合体", "Single-Line Compact", in: lang)
        case .customTemplate: return L10n.text("自定义文字模板", "Custom Text Template", in: lang)
        }
    }

    var shortLabel: String {
        shortLabel(in: L10n.current)
    }

    func shortLabel(in lang: ResolvedLanguage) -> String {
        switch self {
        case .meterBars: return L10n.text("数字+细条", "Meter Bars", in: lang)
        case .stacked: return L10n.text("双行堆叠", "Stacked", in: lang)
        case .rings: return L10n.text("双环仪表", "Dual Rings", in: lang)
        case .inlineCompact: return L10n.text("单行合体", "Inline", in: lang)
        case .customTemplate: return L10n.text("文字模板", "Template", in: lang)
        }
    }
}

struct ProviderItemConfig: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var enabled: Bool
    var showInMenuBar: Bool
    var icon: String
    var format: String
    var mergedSegment: String
    var source: String?

    init(
        id: String,
        name: String,
        enabled: Bool = true,
        showInMenuBar: Bool = true,
        icon: String? = nil,
        format: String = "{primary}%",
        mergedSegment: String? = nil,
        source: String? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.showInMenuBar = showInMenuBar
        self.icon = icon ?? id
        self.format = format
        self.mergedSegment = mergedSegment ?? "\(String(name.prefix(1)).uppercased()):{primary}%"
        self.source = source
    }
}

struct VPNItemConfig: Codable, Equatable, Sendable {
    var enabled: Bool
    var showInMenuBar: Bool
    var mihomoRoot: String
    var format: String
    var mergedSegment: String

    static let `default` = VPNItemConfig(
        enabled: false,
        showInMenuBar: false,
        mihomoRoot: "",
        format: "{region_upper} {latency_ms}ms",
        mergedSegment: "{region_upper}"
    )
}

struct ServerItemConfig: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var sshHost: String
    var diskPath: String?
    var mihomoRoot: String?
    var enabled: Bool
    var showInMenuBar: Bool
    var format: String
    var mergedSegment: String
}

enum SystemMenuBarStyle: String, Codable, CaseIterable, Sendable {
    case cpuMem
    case cpuMemNet
    case allCompact

    var displayName: String {
        displayName(in: L10n.current)
    }

    func displayName(in lang: ResolvedLanguage) -> String {
        switch self {
        case .cpuMem: return L10n.text("极简同构（CPU% + 内存细条）", "Minimal (CPU% + Memory Bar)", in: lang)
        case .cpuMemNet: return L10n.text("同构 + 双行实时网速（推荐）", "CPU/Mem + Live Network (Recommended)", in: lang)
        case .allCompact: return L10n.text("四维全显（CPU/内存 + 网速 + 磁盘读写）", "All-in-One (CPU/Mem + Net + Disk I/O)", in: lang)
        }
    }

    var shortLabel: String {
        shortLabel(in: L10n.current)
    }

    func shortLabel(in lang: ResolvedLanguage) -> String {
        switch self {
        case .cpuMem: return L10n.text("CPU+内存", "CPU + Mem", in: lang)
        case .cpuMemNet: return L10n.text("CPU+网速", "CPU + Net", in: lang)
        case .allCompact: return L10n.text("全量四维", "All Stats", in: lang)
        }
    }
}

struct LocalSystemConfig: Codable, Equatable, Sendable {
    var enabled: Bool
    var showInMenuBar: Bool
    var separateMenuBar: Bool
    var menuBarStyle: SystemMenuBarStyle
    var refreshIntervalSeconds: Int
    var diskPath: String

    static let `default` = LocalSystemConfig(
        enabled: true,
        showInMenuBar: true,
        separateMenuBar: true,
        menuBarStyle: .cpuMemNet,
        refreshIntervalSeconds: 2,
        diskPath: "/"
    )

    enum CodingKeys: String, CodingKey {
        case enabled, showInMenuBar, separateMenuBar, menuBarStyle, refreshIntervalSeconds, diskPath
    }

    init(
        enabled: Bool = true,
        showInMenuBar: Bool = true,
        separateMenuBar: Bool = true,
        menuBarStyle: SystemMenuBarStyle = .cpuMemNet,
        refreshIntervalSeconds: Int = 2,
        diskPath: String = "/"
    ) {
        self.enabled = enabled
        self.showInMenuBar = showInMenuBar
        self.separateMenuBar = separateMenuBar
        self.menuBarStyle = menuBarStyle
        self.refreshIntervalSeconds = max(1, min(10, refreshIntervalSeconds))
        self.diskPath = diskPath.isEmpty ? "/" : diskPath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        self.showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? d.showInMenuBar
        self.separateMenuBar = try c.decodeIfPresent(Bool.self, forKey: .separateMenuBar) ?? d.separateMenuBar
        self.menuBarStyle = try c.decodeIfPresent(SystemMenuBarStyle.self, forKey: .menuBarStyle) ?? d.menuBarStyle
        self.refreshIntervalSeconds = max(1, min(10, try c.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds) ?? d.refreshIntervalSeconds))
        let rawPath = try c.decodeIfPresent(String.self, forKey: .diskPath) ?? d.diskPath
        self.diskPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "/" : rawPath
    }
}

struct PulsarBarConfig: Codable, Equatable, Sendable {
    var version: Int
    var language: AppLanguage
    var displayMode: DisplayMode
    var compactStyle: CompactStyle
    var refreshIntervalSeconds: Int
    var vpnRefreshIntervalSeconds: Int
    var serverRefreshIntervalSeconds: Int
    var showUsedPercent: Bool
    var monospacedDigits: Bool
    var fontSize: Double
    var lowQuotaThreshold: Int
    var criticalQuotaThreshold: Int
    var mergedFormat: String
    var providers: [ProviderItemConfig]
    var vpn: VPNItemConfig
    var localSystem: LocalSystemConfig
    var servers: [ServerItemConfig]

    static let `default` = PulsarBarConfig(
        version: 1,
        language: .system,
        displayMode: .merged,
        compactStyle: .meterBars,
        refreshIntervalSeconds: 180,
        vpnRefreshIntervalSeconds: 15,
        serverRefreshIntervalSeconds: 60,
        showUsedPercent: false,
        monospacedDigits: true,
        fontSize: 12,
        lowQuotaThreshold: 20,
        criticalQuotaThreshold: 5,
        mergedFormat: "{antigravity}  {codex}",
        providers: [
            ProviderItemConfig(
                id: "antigravity",
                name: "Antigravity",
                enabled: true,
                showInMenuBar: true,
                icon: "antigravity",
                format: "{gemini_5h}% {gemini_w}%",
                mergedSegment: "A:{gemini_5h}%/{gemini_w}%"
            ),
            ProviderItemConfig(
                id: "codex",
                name: "Codex",
                enabled: true,
                showInMenuBar: true,
                icon: "codex",
                format: "{session}% {session_reset}",
                mergedSegment: "C:{session}%"
            ),
        ],
        vpn: .default,
        localSystem: .default,
        servers: []
    )

    /// Builds a clean initial config tailored to the AI tools actually installed on this Mac.
    static func initialDetected() -> PulsarBarConfig {
        let detected = ProviderAutoDetector.detectInstalled()
        var cfg = PulsarBarConfig.default
        cfg.providers = detected
        if !detected.isEmpty {
            cfg.mergedFormat = detected.map { "{\($0.id)}" }.joined(separator: "  ")
        }
        return cfg
    }

    /// Personal VPN and SSH server modules stay completely invisible unless configured locally.
    var hasExtraModulesConfigured: Bool {
        vpn.enabled
            || !vpn.mihomoRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !servers.isEmpty
    }

    /// True when the system monitor (local Mac + remote servers) lives in its own dedicated menu bar item & popover.
    var usesSeparateSystemMenuBar: Bool {
        localSystem.separateMenuBar && (localSystem.enabled || servers.contains(where: \.enabled))
    }

    enum CodingKeys: String, CodingKey {
        case version, language, displayMode, compactStyle, refreshIntervalSeconds, vpnRefreshIntervalSeconds
        case serverRefreshIntervalSeconds, showUsedPercent, monospacedDigits, fontSize
        case lowQuotaThreshold, criticalQuotaThreshold, mergedFormat
        case providers, vpn, localSystem, servers
    }

    init(
        version: Int,
        language: AppLanguage = .system,
        displayMode: DisplayMode,
        compactStyle: CompactStyle = .meterBars,
        refreshIntervalSeconds: Int,
        vpnRefreshIntervalSeconds: Int,
        serverRefreshIntervalSeconds: Int,
        showUsedPercent: Bool,
        monospacedDigits: Bool,
        fontSize: Double,
        lowQuotaThreshold: Int,
        criticalQuotaThreshold: Int,
        mergedFormat: String,
        providers: [ProviderItemConfig],
        vpn: VPNItemConfig,
        localSystem: LocalSystemConfig = .default,
        servers: [ServerItemConfig]
    ) {
        self.version = version
        self.language = language
        self.displayMode = displayMode
        self.compactStyle = compactStyle
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.vpnRefreshIntervalSeconds = vpnRefreshIntervalSeconds
        self.serverRefreshIntervalSeconds = serverRefreshIntervalSeconds
        self.showUsedPercent = showUsedPercent
        self.monospacedDigits = monospacedDigits
        self.fontSize = fontSize
        self.lowQuotaThreshold = lowQuotaThreshold
        self.criticalQuotaThreshold = criticalQuotaThreshold
        self.mergedFormat = mergedFormat
        self.providers = providers
        self.vpn = vpn
        self.localSystem = localSystem
        self.servers = servers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        self.version = try c.decodeIfPresent(Int.self, forKey: .version) ?? d.version
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? d.language
        self.displayMode = try c.decodeIfPresent(DisplayMode.self, forKey: .displayMode) ?? d.displayMode
        self.compactStyle = try c.decodeIfPresent(CompactStyle.self, forKey: .compactStyle) ?? d.compactStyle
        self.refreshIntervalSeconds = max(30, try c.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds) ?? d.refreshIntervalSeconds)
        self.vpnRefreshIntervalSeconds = max(5, try c.decodeIfPresent(Int.self, forKey: .vpnRefreshIntervalSeconds) ?? d.vpnRefreshIntervalSeconds)
        self.serverRefreshIntervalSeconds = max(15, try c.decodeIfPresent(Int.self, forKey: .serverRefreshIntervalSeconds) ?? d.serverRefreshIntervalSeconds)
        self.showUsedPercent = try c.decodeIfPresent(Bool.self, forKey: .showUsedPercent) ?? d.showUsedPercent
        self.monospacedDigits = try c.decodeIfPresent(Bool.self, forKey: .monospacedDigits) ?? d.monospacedDigits
        self.fontSize = min(16, max(9, try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize))
        self.lowQuotaThreshold = try c.decodeIfPresent(Int.self, forKey: .lowQuotaThreshold) ?? d.lowQuotaThreshold
        self.criticalQuotaThreshold = try c.decodeIfPresent(Int.self, forKey: .criticalQuotaThreshold) ?? d.criticalQuotaThreshold
        self.mergedFormat = try c.decodeIfPresent(String.self, forKey: .mergedFormat) ?? d.mergedFormat
        self.providers = try c.decodeIfPresent([ProviderItemConfig].self, forKey: .providers) ?? d.providers
        self.vpn = try c.decodeIfPresent(VPNItemConfig.self, forKey: .vpn) ?? d.vpn
        self.localSystem = try c.decodeIfPresent(LocalSystemConfig.self, forKey: .localSystem) ?? d.localSystem
        self.servers = try c.decodeIfPresent([ServerItemConfig].self, forKey: .servers) ?? d.servers
    }
}

enum ProviderAutoDetector {
    /// Fast, zero-network, zero-permission scan for locally installed & configured AI coding agents.
    static func detectInstalled() -> [ProviderItemConfig] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let searchDirs = CodexBarClient.extraSearchPaths()

        func exists(_ path: String) -> Bool {
            fm.fileExists(atPath: path)
        }

        func hasExecutable(_ name: String) -> Bool {
            searchDirs.contains { fm.isExecutableFile(atPath: "\($0)/\(name)") }
        }

        var found: [ProviderItemConfig] = []

        // 1. Antigravity
        if exists("/Applications/Antigravity.app")
            || exists("\(home)/Applications/Antigravity.app")
            || exists("\(home)/.gemini/antigravity")
        {
            found.append(ProviderItemConfig(
                id: "antigravity",
                name: "Antigravity",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "antigravity",
                format: "{gemini_5h}% {gemini_w}%",
                mergedSegment: "A:{gemini_5h}%/{gemini_w}%"
            ))
        }

        // 2. Codex (OpenAI)
        if exists("\(home)/.codex/auth.json")
            || (exists("\(home)/.codex") && hasExecutable("codex"))
        {
            found.append(ProviderItemConfig(
                id: "codex",
                name: "Codex",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "codex",
                format: "{session}% {session_reset}",
                mergedSegment: "C:{session}%"
            ))
        }

        // 3. Claude (Claude Code / Claude Desktop)
        if exists("\(home)/.claude/.credentials.json")
            || (exists("\(home)/.claude") && hasExecutable("claude"))
            || exists("/Applications/Claude.app")
            || exists("\(home)/Applications/Claude.app")
        {
            found.append(ProviderItemConfig(
                id: "claude",
                name: "Claude",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "claude",
                format: "{session}% {weekly}%",
                mergedSegment: "Cl:{session}%"
            ))
        }

        // 4. Cursor
        if (exists("/Applications/Cursor.app") || exists("\(home)/Applications/Cursor.app"))
            && exists("\(home)/Library/Application Support/Cursor")
        {
            found.append(ProviderItemConfig(
                id: "cursor",
                name: "Cursor",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "cursor",
                format: "{weekly}%",
                mergedSegment: "Cu:{weekly}%"
            ))
        }

        // 5. Gemini CLI
        if exists("\(home)/.gemini/oauth_creds.json")
            || (exists("\(home)/.gemini/settings.json") && hasExecutable("gemini"))
        {
            found.append(ProviderItemConfig(
                id: "gemini",
                name: "Gemini",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "gemini",
                format: "{session}% {weekly}%",
                mergedSegment: "G:{session}%"
            ))
        }

        // 6. Windsurf
        if (exists("/Applications/Windsurf.app") || exists("\(home)/Applications/Windsurf.app"))
            && exists("\(home)/Library/Application Support/Windsurf")
        {
            found.append(ProviderItemConfig(
                id: "windsurf",
                name: "Windsurf",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "windsurf",
                format: "{primary}%",
                mergedSegment: "W:{primary}%"
            ))
        }

        // 7. Kiro
        if (exists("/Applications/Kiro.app") || exists("\(home)/Applications/Kiro.app"))
            && exists("\(home)/Library/Application Support/Kiro")
        {
            found.append(ProviderItemConfig(
                id: "kiro",
                name: "Kiro",
                enabled: true,
                showInMenuBar: found.count < 3,
                icon: "kiro",
                format: "{primary}%",
                mergedSegment: "K:{primary}%"
            ))
        }

        return found
    }
}

enum ConfigStorage {
    static var configDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/pulsarbar", isDirectory: true)
    }

    static var configFileURL: URL {
        configDirectory.appendingPathComponent("config.json", isDirectory: false)
    }

    static func loadOrCreate() -> (config: PulsarBarConfig, error: String?) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: configFileURL.path) {
            let initial = PulsarBarConfig.initialDetected()
            do {
                try save(initial)
                return (initial, nil)
            } catch {
                return (initial, L10n.text("无法创建配置文件：\(error.localizedDescription)", "Failed to create config file: \(error.localizedDescription)"))
            }
        }
        return load()
    }

    static func load() -> (config: PulsarBarConfig, error: String?) {
        do {
            let data = try Data(contentsOf: configFileURL)
            let decoded = try JSONDecoder().decode(PulsarBarConfig.self, from: data)
            return (decoded, nil)
        } catch {
            return (.default, L10n.text("配置解析失败（已暂用默认配置）：\(error.localizedDescription)", "Failed to parse config (using defaults): \(error.localizedDescription)"))
        }
    }

    static func save(_ config: PulsarBarConfig) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(config)
        let tempURL = configDirectory.appendingPathComponent(".config.json.tmp.\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)
        _ = try fm.replaceItemAt(configFileURL, withItemAt: tempURL)
    }
}

final class ConfigDirectoryWatcher: @unchecked Sendable {
    private let directoryURL: URL
    private let onChange: @Sendable () -> Void
    private var fd: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "dev.pulsarbar.config-watcher")
    private var debounceWork: DispatchWorkItem?
    private var lastIgnoreUntil: Date = .distantPast

    init(directoryURL: URL, onChange: @escaping @Sendable () -> Void) {
        self.directoryURL = directoryURL
        self.onChange = onChange
    }

    func suppressNextEvents(for seconds: TimeInterval = 1.0) {
        queue.async { [weak self] in
            self?.lastIgnoreUntil = Date().addingTimeInterval(seconds)
        }
    }

    func start() {
        stop()
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        fd = open(directoryURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend, .attrib],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            guard let self else { return }
            if Date() < self.lastIgnoreUntil { return }
            self.debounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.onChange()
            }
            self.debounceWork = work
            self.queue.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
        src.setCancelHandler { [fd = self.fd] in
            if fd >= 0 { close(fd) }
        }
        source = src
        src.resume()
    }

    func stop() {
        debounceWork?.cancel()
        debounceWork = nil
        source?.cancel()
        source = nil
        fd = -1
    }

    deinit {
        stop()
    }
}
