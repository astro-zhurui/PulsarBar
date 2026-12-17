// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

enum DisplayMode: String, Codable, CaseIterable, Sendable {
    case merged
    case separate

    var displayName: String {
        switch self {
        case .merged: return "合并单图标"
        case .separate: return "独立图标"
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
        switch self {
        case .meterBars: return "5h 数字 + 底部细进度条"
        case .stacked: return "双行紧凑堆叠"
        case .rings: return "极简双环仪表"
        case .inlineCompact: return "单行精简合体"
        case .customTemplate: return "自定义文字模板"
        }
    }

    var shortLabel: String {
        switch self {
        case .meterBars: return "数字+细条"
        case .stacked: return "双行堆叠"
        case .rings: return "双环仪表"
        case .inlineCompact: return "单行合体"
        case .customTemplate: return "文字模板"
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
        switch self {
        case .cpuMem: return "极简同构（CPU% + 内存细条）"
        case .cpuMemNet: return "同构 + 双行实时网速（推荐）"
        case .allCompact: return "四维全显（CPU/内存 + 网速 + 磁盘读写）"
        }
    }

    var shortLabel: String {
        switch self {
        case .cpuMem: return "CPU+内存"
        case .cpuMemNet: return "CPU+网速"
        case .allCompact: return "全量四维"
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
        case version, displayMode, compactStyle, refreshIntervalSeconds, vpnRefreshIntervalSeconds
        case serverRefreshIntervalSeconds, showUsedPercent, monospacedDigits, fontSize
        case lowQuotaThreshold, criticalQuotaThreshold, mergedFormat
        case providers, vpn, localSystem, servers
    }

    init(
        version: Int,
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
            do {
                try save(.default)
                return (.default, nil)
            } catch {
                return (.default, "无法创建配置文件：\(error.localizedDescription)")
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
            return (.default, "配置解析失败（已暂用默认配置）：\(error.localizedDescription)")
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
