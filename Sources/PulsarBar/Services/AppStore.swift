// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import Combine
import Foundation

@MainActor
final class AppStore: ObservableObject {
    @Published var config: PulsarBarConfig
    @Published var configError: String?
    @Published var providerSnapshots: [String: ProviderUsageSnapshot] = [:]
    @Published var vpnStatus: VPNStatusSnapshot?
    @Published var localSystemSnapshot: LocalSystemSnapshot?
    @Published var serverSnapshots: [String: ServerStatusSnapshot] = [:]
    @Published var isRefreshingProviders = false
    @Published var isRefreshingVPN = false
    @Published var isRefreshingServers = false
    @Published var isRestartingLocalVPN = false
    @Published var localVPNActionError: String?
    @Published var restartingServerVPNIds: Set<String> = []
    @Published var remoteVPNActionErrors: [String: String] = [:]
    @Published var liveStreamingServerIds: Set<String> = []
    @Published var isSystemPopoverVisible = false
    @Published var autoDetectMessage: String?
    @Published var now: Date = Date()
    @Published var launchAtLogin: Bool

    var onRenderNeeded: (() -> Void)?
    var onSystemRenderNeeded: (() -> Void)?
    var onLanguageChanged: (() -> Void)?

    private let localMonitor = LocalSystemMonitor()
    private var configWatcher: ConfigDirectoryWatcher?
    private var providerTimer: Timer?
    private var vpnTimer: Timer?
    private var serverTimer: Timer?
    private var localSystemTimer: Timer?
    private var clockTimer: Timer?
    private var localVPNRestartTask: Task<Void, Never>?
    private var remoteVPNRestartTasks: [String: Task<Void, Never>] = [:]
    private var isUsagePopoverVisible = false
    private var serverLiveStreams: [String: (token: UUID, handle: ServerLiveStreamHandle)] = [:]
    private var serverLiveRetryTasks: [String: Task<Void, Never>] = [:]
    private var providerRetryTask: Task<Void, Never>?
    private var wakeRefreshTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var retryingProviderIds: Set<String> = []
    private var hasScheduledTransientProviderRetry = false
    private var wasLocalVPNHealthy = false

    init() {
        let loaded = ConfigStorage.loadOrCreate()
        L10n.update(loaded.config.language)
        self.config = loaded.config
        self.configError = loaded.error
        self.launchAtLogin = LaunchAgentManager.isEnabled
        setupConfigWatcher()
        setupWakeObserver()
        scheduleTimers()
    }

    func start() {
        refreshAll()
    }

    func stop() {
        configWatcher?.stop()
        providerTimer?.invalidate()
        vpnTimer?.invalidate()
        serverTimer?.invalidate()
        localSystemTimer?.invalidate()
        clockTimer?.invalidate()
        localVPNRestartTask?.cancel()
        localVPNRestartTask = nil
        providerRetryTask?.cancel()
        providerRetryTask = nil
        wakeRefreshTask?.cancel()
        wakeRefreshTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        for task in remoteVPNRestartTasks.values {
            task.cancel()
        }
        remoteVPNRestartTasks.removeAll()
        stopAllServerLiveStreams()
    }

    private func setupWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleWakeRefresh()
            }
        }
    }

    private func scheduleWakeRefresh() {
        wakeRefreshTask?.cancel()
        wakeRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.refreshAll()
        }
    }

    private var shouldLiveStreamSystem: Bool {
        if config.usesSeparateSystemMenuBar {
            return isSystemPopoverVisible
        }
        return isUsagePopoverVisible || isSystemPopoverVisible
    }

    func setUsagePopoverVisible(_ visible: Bool) {
        guard visible != isUsagePopoverVisible else { return }
        isUsagePopoverVisible = visible
        syncSystemLiveActivity()
    }

    func setSystemPopoverVisible(_ visible: Bool) {
        guard visible != isSystemPopoverVisible else { return }
        isSystemPopoverVisible = visible
        syncSystemLiveActivity()
    }

    private func syncSystemLiveActivity() {
        scheduleLocalSystemTimer()
        if shouldLiveStreamSystem {
            refreshLocalSystem()
            syncServerLiveStreams()
        } else {
            stopAllServerLiveStreams()
        }
    }

    // MARK: - Config Management

    private func setupConfigWatcher() {
        let watcher = ConfigDirectoryWatcher(directoryURL: ConfigStorage.configDirectory) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reloadConfigFromDisk()
            }
        }
        watcher.start()
        self.configWatcher = watcher
    }

    func reloadConfigFromDisk() {
        let loaded = ConfigStorage.load()
        self.configError = loaded.error
        if loaded.error == nil {
            let old = self.config
            L10n.update(loaded.config.language)
            self.config = loaded.config
            if old.language != loaded.config.language {
                onLanguageChanged?()
            }
            let intervalsChanged =
                old.refreshIntervalSeconds != loaded.config.refreshIntervalSeconds ||
                old.vpnRefreshIntervalSeconds != loaded.config.vpnRefreshIntervalSeconds ||
                old.serverRefreshIntervalSeconds != loaded.config.serverRefreshIntervalSeconds ||
                old.localSystem != loaded.config.localSystem
            if intervalsChanged {
                scheduleTimers()
            }
            onRenderNeeded?()
            if old.providers.map(\.id) != loaded.config.providers.map(\.id) ||
                old.servers.map(\.id) != loaded.config.servers.map(\.id) ||
                old.vpn.enabled != loaded.config.vpn.enabled ||
                old.localSystem.enabled != loaded.config.localSystem.enabled
            {
                refreshAll()
            }
            if (old.servers != loaded.config.servers || old.localSystem.separateMenuBar != loaded.config.localSystem.separateMenuBar) {
                if shouldLiveStreamSystem {
                    stopAllServerLiveStreams()
                    syncServerLiveStreams()
                } else {
                    stopAllServerLiveStreams()
                }
            }
        }
    }

    func saveConfig(_ newConfig: PulsarBarConfig, triggerRefresh: Bool = false) {
        let oldServers = self.config.servers
        let oldSeparate = self.config.localSystem.separateMenuBar
        let languageChanged = self.config.language != newConfig.language
        L10n.update(newConfig.language)
        self.config = newConfig
        configWatcher?.suppressNextEvents(for: 1.0)
        do {
            try ConfigStorage.save(newConfig)
            self.configError = nil
        } catch {
            self.configError = L10n.text("保存配置失败：\(error.localizedDescription)", "Failed to save config: \(error.localizedDescription)")
        }
        scheduleTimers()
        if languageChanged {
            onLanguageChanged?()
        }
        onRenderNeeded?()
        if triggerRefresh {
            refreshAll()
        }
        if oldServers != newConfig.servers || oldSeparate != newConfig.localSystem.separateMenuBar {
            if shouldLiveStreamSystem {
                stopAllServerLiveStreams()
                syncServerLiveStreams()
            } else {
                stopAllServerLiveStreams()
            }
        }
    }

    func resetDefaultConfig() {
        saveConfig(.initialDetected(), triggerRefresh: true)
    }

    @discardableResult
    func autoDetectAndMergeProviders() -> Int {
        let detected = ProviderAutoDetector.detectInstalled()
        var updated = config
        let existingIds = Set(updated.providers.map { $0.id.lowercased() })
        var addedCount = 0
        for item in detected where !existingIds.contains(item.id.lowercased()) {
            var adjusted = item
            let shownCount = updated.providers.filter { $0.enabled && $0.showInMenuBar }.count
            adjusted.showInMenuBar = shownCount < 3
            updated.providers.append(adjusted)
            addedCount += 1
        }
        if addedCount > 0 {
            autoDetectMessage = nil
            saveConfig(updated, triggerRefresh: true)
        } else {
            autoDetectMessage = detected.isEmpty
                ? L10n.text("未检测到已安装的 AI 编程工具，可在偏好设置中手动添加。", "No installed AI coding tools detected locally. Add one manually in Preferences.")
                : L10n.text("检测到的工具已全部在列表中。", "All detected tools are already configured.")
        }
        return addedCount
    }

    func toggleDisplayMode() {
        var updated = config
        updated.displayMode = (config.displayMode == .separate) ? .merged : .separate
        saveConfig(updated)
    }

    func setCompactStyle(_ style: CompactStyle) {
        var updated = config
        updated.displayMode = .merged
        updated.compactStyle = style
        saveConfig(updated)
    }

    func setSeparateMode() {
        var updated = config
        updated.displayMode = .separate
        saveConfig(updated)
    }

    func setSystemMenuBarStyle(_ style: SystemMenuBarStyle) {
        var updated = config
        updated.localSystem.menuBarStyle = style
        saveConfig(updated)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAgentManager.setEnabled(enabled)
            self.launchAtLogin = enabled
        } catch {
            self.configError = L10n.text("开机自启设置失败：\(error.localizedDescription)", "Failed to update Launch at Login: \(error.localizedDescription)")
        }
    }

    // MARK: - Timers & Refreshing

    private func scheduleTimers() {
        providerTimer?.invalidate()
        vpnTimer?.invalidate()
        serverTimer?.invalidate()
        clockTimer?.invalidate()

        let aiInterval = TimeInterval(max(30, config.refreshIntervalSeconds))
        providerTimer = Timer.scheduledTimer(withTimeInterval: aiInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshProviders() }
        }

        let vpnInterval = TimeInterval(max(5, config.vpnRefreshIntervalSeconds))
        vpnTimer = Timer.scheduledTimer(withTimeInterval: vpnInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshVPN() }
        }

        let srvInterval = TimeInterval(max(15, config.serverRefreshIntervalSeconds))
        serverTimer = Timer.scheduledTimer(withTimeInterval: srvInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshServers() }
        }

        // Tick every 30s to keep reset countdowns fresh without hitting external APIs
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.now = Date()
                self.onRenderNeeded?()
            }
        }

        scheduleLocalSystemTimer()
    }

    private func scheduleLocalSystemTimer() {
        localSystemTimer?.invalidate()
        localSystemTimer = nil

        guard config.localSystem.enabled else {
            localSystemSnapshot = nil
            return
        }

        let interval: TimeInterval
        if shouldLiveStreamSystem {
            interval = 1.0
        } else if config.localSystem.showInMenuBar {
            interval = TimeInterval(max(1, config.localSystem.refreshIntervalSeconds))
        } else {
            interval = 5.0
        }

        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshLocalSystem()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        localSystemTimer = timer
    }

    func refreshAll() {
        refreshProviders()
        refreshVPN()
        refreshLocalSystem()
        refreshServers()
    }

    func refreshSystemAll() {
        refreshLocalSystem()
        refreshServers()
    }

    func refreshLocalSystem() {
        guard config.localSystem.enabled else {
            localSystemSnapshot = nil
            return
        }
        let diskPath = config.localSystem.diskPath
        let snap = localMonitor.sample(diskPath: diskPath)
        self.localSystemSnapshot = snap
        if config.usesSeparateSystemMenuBar {
            onSystemRenderNeeded?()
        } else {
            onRenderNeeded?()
        }
    }

    func refreshProviders() {
        let enabledProviders = config.providers.filter(\.enabled)
        guard !enabledProviders.isEmpty else {
            onRenderNeeded?()
            return
        }
        if isRefreshingProviders { return }
        isRefreshingProviders = true
        providerRetryTask?.cancel()
        providerRetryTask = nil

        Task { [weak self] in
            await withTaskGroup(of: (String, ProviderUsageSnapshot).self) { group in
                for item in enabledProviders {
                    group.addTask {
                        let snap = await CodexBarClient.fetch(provider: item)
                        return (item.id, snap)
                    }
                }
                for await (id, snap) in group {
                    await MainActor.run {
                        guard let self else { return }
                        self.applyProviderSnapshot(id: id, snap: snap)
                    }
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.isRefreshingProviders = false
                self.onRenderNeeded?()
                self.scheduleTransientProviderRetryIfNeeded()
            }
        }
    }

    private func applyProviderSnapshot(id: String, snap: ProviderUsageSnapshot) {
        // Keep previous valid data if new fetch hit a transient error, while recording error
        if snap.hasData || providerSnapshots[id] == nil {
            providerSnapshots[id] = snap
        } else if let prev = providerSnapshots[id] {
            providerSnapshots[id] = ProviderUsageSnapshot(
                providerId: prev.providerId,
                source: prev.source,
                plan: prev.plan,
                primaryLabel: prev.primaryLabel,
                secondaryLabel: prev.secondaryLabel,
                primary: prev.primary,
                secondary: prev.secondary,
                tertiary: prev.tertiary,
                extraWindows: prev.extraWindows,
                updatedAt: prev.updatedAt,
                error: snap.error
            )
        }
        now = Date()
        onRenderNeeded?()
    }

    private func scheduleTransientProviderRetryIfNeeded() {
        let hasTransientError = config.providers
            .filter(\.enabled)
            .contains { CodexBarClient.isTransientNetworkError(providerSnapshots[$0.id]?.error) }

        guard hasTransientError else {
            hasScheduledTransientProviderRetry = false
            return
        }
        guard !hasScheduledTransientProviderRetry else { return }
        hasScheduledTransientProviderRetry = true

        providerRetryTask?.cancel()
        providerRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.providerRetryTask = nil
            self.refreshErroredProviders()
        }
    }

    func refreshErroredProviders() {
        let errored = config.providers.filter { item in
            guard item.enabled, !retryingProviderIds.contains(item.id) else { return false }
            guard let err = providerSnapshots[item.id]?.error, !err.isEmpty else { return false }
            return true
        }
        guard !errored.isEmpty, !isRefreshingProviders else { return }

        for item in errored {
            retryingProviderIds.insert(item.id)
        }

        Task { [weak self] in
            await withTaskGroup(of: (String, ProviderUsageSnapshot).self) { group in
                for item in errored {
                    group.addTask {
                        let snap = await CodexBarClient.fetch(provider: item)
                        return (item.id, snap)
                    }
                }
                for await (id, snap) in group {
                    await MainActor.run {
                        guard let self else { return }
                        self.retryingProviderIds.remove(id)
                        self.applyProviderSnapshot(id: id, snap: snap)
                    }
                }
            }
            await MainActor.run {
                guard let self else { return }
                let stillHasError = self.config.providers
                    .filter(\.enabled)
                    .contains { CodexBarClient.isTransientNetworkError(self.providerSnapshots[$0.id]?.error) }
                if !stillHasError {
                    self.hasScheduledTransientProviderRetry = false
                }
                self.onRenderNeeded?()
            }
        }
    }

    func refreshVPN() {
        guard config.vpn.enabled else {
            vpnStatus = nil
            onRenderNeeded?()
            return
        }
        if isRefreshingVPN || isRestartingLocalVPN { return }
        isRefreshingVPN = true
        let root = config.vpn.mihomoRoot

        Task { [weak self] in
            let snap = await MihomoVPNClient.fetchStatus(mihomoRoot: root)
            await MainActor.run {
                guard let self else { return }
                self.vpnStatus = snap
                let nowHealthy = snap.isConnected && snap.isHealthy
                if nowHealthy {
                    self.localVPNActionError = nil
                }
                let recovered = nowHealthy && !self.wasLocalVPNHealthy
                self.wasLocalVPNHealthy = nowHealthy
                self.isRefreshingVPN = false
                self.onRenderNeeded?()
                if recovered {
                    self.refreshErroredProviders()
                }
            }
        }
    }

    func refreshServers() {
        let enabledServers = config.servers.filter { $0.enabled && !liveStreamingServerIds.contains($0.id) }
        guard !enabledServers.isEmpty else {
            onRenderNeeded?()
            return
        }
        if isRefreshingServers { return }
        isRefreshingServers = true

        Task { [weak self] in
            await withTaskGroup(of: (String, ServerStatusSnapshot).self) { group in
                for srv in enabledServers {
                    group.addTask {
                        let snap = await ServerSSHClient.fetchStatus(server: srv)
                        return (srv.id, snap)
                    }
                }
                for await (id, snap) in group {
                    await MainActor.run {
                        guard let self else { return }
                        if self.liveStreamingServerIds.contains(id) {
                            return
                        }
                        if self.restartingServerVPNIds.contains(id) {
                            let existingVPN = self.serverSnapshots[id]?.remoteVPN
                            self.serverSnapshots[id] = snap.updatingRemoteVPN(existingVPN, updatedAt: snap.updatedAt)
                        } else {
                            self.serverSnapshots[id] = snap
                            if snap.remoteVPN?.isActive == true && snap.remoteVPN?.isHealthy == true {
                                self.remoteVPNActionErrors[id] = nil
                            }
                        }
                        self.onRenderNeeded?()
                    }
                }
            }
            await MainActor.run {
                self?.isRefreshingServers = false
                self?.onRenderNeeded?()
            }
        }
    }

    // MARK: - Live Server Streams (1s while popover is open)

    private func syncServerLiveStreams() {
        guard shouldLiveStreamSystem else {
            stopAllServerLiveStreams()
            return
        }
        let enabledServers = config.servers.filter(\.enabled)
        let enabledIds = Set(enabledServers.map(\.id))

        for id in Array(serverLiveStreams.keys) where !enabledIds.contains(id) {
            serverLiveStreams.removeValue(forKey: id)?.handle.stop()
            liveStreamingServerIds.remove(id)
        }
        for id in Array(serverLiveRetryTasks.keys) where !enabledIds.contains(id) {
            serverLiveRetryTasks.removeValue(forKey: id)?.cancel()
        }

        for srv in enabledServers where serverLiveStreams[srv.id] == nil {
            startLiveStream(for: srv)
        }
    }

    private func startLiveStream(for server: ServerItemConfig) {
        let serverId = server.id
        let showInMenuBar = server.showInMenuBar
        let streamToken = UUID()
        serverLiveRetryTasks.removeValue(forKey: serverId)?.cancel()

        let handle = ServerSSHClient.startLiveStream(
            server: server,
            onSnapshot: { [weak self] snap in
                Task { @MainActor [weak self] in
                    guard let self, self.serverLiveStreams[serverId]?.token == streamToken else { return }
                    self.liveStreamingServerIds.insert(serverId)
                    if self.restartingServerVPNIds.contains(serverId) {
                        let existingVPN = self.serverSnapshots[serverId]?.remoteVPN
                        self.serverSnapshots[serverId] = snap.updatingRemoteVPN(existingVPN, updatedAt: snap.updatedAt)
                    } else {
                        self.serverSnapshots[serverId] = snap
                        if snap.remoteVPN?.isActive == true && snap.remoteVPN?.isHealthy == true {
                            self.remoteVPNActionErrors[serverId] = nil
                        }
                    }
                    if showInMenuBar {
                        self.onRenderNeeded?()
                    }
                }
            },
            onEnded: { [weak self] errMsg in
                Task { @MainActor [weak self] in
                    guard let self, self.serverLiveStreams[serverId]?.token == streamToken else { return }
                    self.serverLiveStreams.removeValue(forKey: serverId)
                    self.liveStreamingServerIds.remove(serverId)

                    if let errMsg, !errMsg.isEmpty, self.serverSnapshots[serverId] == nil {
                        self.serverSnapshots[serverId] = ServerStatusSnapshot(
                            serverId: serverId,
                            isOnline: false,
                            load1: nil,
                            load5: nil,
                            load15: nil,
                            cores: nil,
                            cpuUserPercent: nil,
                            cpuSysPercent: nil,
                            gpus: [],
                            memUsedMB: nil,
                            memTotalMB: nil,
                            diskUsedPercent: nil,
                            diskAvail: nil,
                            uptimeText: nil,
                            userProcessCount: nil,
                            remoteVPN: nil,
                            updatedAt: Date(),
                            error: errMsg
                        )
                    }

                    guard self.shouldLiveStreamSystem else { return }
                    self.serverLiveRetryTasks[serverId] = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled, let self, self.shouldLiveStreamSystem else { return }
                        if let current = self.config.servers.first(where: { $0.id == serverId && $0.enabled }),
                           self.serverLiveStreams[serverId] == nil
                        {
                            self.startLiveStream(for: current)
                        }
                    }
                }
            }
        )
        serverLiveStreams[serverId] = (token: streamToken, handle: handle)
    }

    private func stopAllServerLiveStreams() {
        for task in serverLiveRetryTasks.values {
            task.cancel()
        }
        serverLiveRetryTasks.removeAll()
        for entry in serverLiveStreams.values {
            entry.handle.stop()
        }
        serverLiveStreams.removeAll()
        liveStreamingServerIds.removeAll()
    }

    // MARK: - VPN Restart Actions

    func restartLocalVPN() {
        guard config.vpn.enabled, !isRestartingLocalVPN else { return }
        let root = config.vpn.mihomoRoot
        isRestartingLocalVPN = true
        wasLocalVPNHealthy = false
        localVPNActionError = nil
        onRenderNeeded?()

        localVPNRestartTask?.cancel()
        localVPNRestartTask = Task { [weak self] in
            let startedAt = Date()
            let result = await MihomoVPNClient.restart(mihomoRoot: root)
            guard !Task.isCancelled else { return }

            if !result.ok {
                await MainActor.run {
                    guard let self else { return }
                    self.localVPNActionError = result.error ?? L10n.text("重启请求失败", "Restart request failed")
                    self.isRestartingLocalVPN = false
                    self.localVPNRestartTask = nil
                    self.onRenderNeeded?()
                }
                return
            }

            let deadline = Date().addingTimeInterval(60)
            var pollIndex = 0
            while !Task.isCancelled && Date() < deadline {
                let delayNs: UInt64 = pollIndex == 0 ? 250_000_000 : 1_500_000_000
                pollIndex += 1
                try? await Task.sleep(nanoseconds: delayNs)
                if Task.isCancelled { break }

                let snap = await MihomoVPNClient.fetchStatus(mihomoRoot: root)
                if Task.isCancelled { break }

                let finished: Bool = await MainActor.run {
                    guard let self else { return true }
                    self.vpnStatus = snap
                    self.onRenderNeeded?()

                    if snap.isConnected && !snap.isHealthPending {
                        if snap.isHealthy {
                            self.localVPNActionError = nil
                            self.wasLocalVPNHealthy = true
                            self.refreshErroredProviders()
                        } else {
                            self.wasLocalVPNHealthy = false
                        }
                        return true
                    }
                    let lower = snap.phase.lowercased()
                    if lower == "error" || lower == "recovery" {
                        self.localVPNActionError = L10n.text(
                            "重连异常（\(snap.phase)），可点击“打开 vpn”查看",
                            "Reconnect error (\(snap.phase)); click Open vpn to inspect"
                        )
                        return true
                    }
                    if lower == "stopped" {
                        return true
                    }
                    if !snap.isRunning && Date().timeIntervalSince(startedAt) > 3.0 {
                        self.localVPNActionError = snap.error ?? L10n.text("VPN 后台未响应", "VPN daemon unresponsive")
                        return true
                    }
                    return false
                }
                if finished { break }
            }

            await MainActor.run {
                guard let self else { return }
                self.isRestartingLocalVPN = false
                self.localVPNRestartTask = nil
                self.onRenderNeeded?()
            }
        }
    }

    func restartRemoteVPN(server: ServerItemConfig) {
        let root = (server.mihomoRoot ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !root.isEmpty, !restartingServerVPNIds.contains(server.id) else { return }

        restartingServerVPNIds.insert(server.id)
        remoteVPNActionErrors[server.id] = nil
        onRenderNeeded?()

        remoteVPNRestartTasks[server.id]?.cancel()
        remoteVPNRestartTasks[server.id] = Task { [weak self] in
            let result = await ServerSSHClient.restartRemoteVPN(server: server)
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self else { return }
                self.restartingServerVPNIds.remove(server.id)
                self.remoteVPNRestartTasks.removeValue(forKey: server.id)

                if let vpnSnap = result.snapshot {
                    if let existing = self.serverSnapshots[server.id] {
                        self.serverSnapshots[server.id] = existing.updatingRemoteVPN(vpnSnap)
                    } else {
                        self.refreshServers()
                    }
                }
                if !result.ok {
                    self.remoteVPNActionErrors[server.id] = result.error ?? L10n.text("远程 VPN 重启失败", "Remote VPN restart failed")
                } else {
                    self.remoteVPNActionErrors[server.id] = nil
                }
                self.onRenderNeeded?()
            }
        }
    }

    // MARK: - Quick Actions

    func openConfigInEditor() {
        NSWorkspace.shared.open(ConfigStorage.configFileURL)
    }

    func revealConfigInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([ConfigStorage.configFileURL])
    }

    func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
    }

    func openVPNInTerminal() {
        runInTerminal("vpn")
    }

    func openSSHInTerminal(host: String) {
        let safe = sanitizeHostForShell(host)
        runInTerminal("ssh \(safe)")
    }

    func openRemoteVPNInTerminal(host: String) {
        let safe = sanitizeHostForShell(host)
        runInTerminal("ssh -t \(safe) 'export PATH=\"$HOME/.local/bin:$PATH\"; vpn'")
    }

    private func sanitizeHostForShell(_ host: String) -> String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    private static let iTermBundleID = "com.googlecode.iterm2"

    private static func isITermInstalled() -> Bool {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: iTermBundleID),
           FileManager.default.fileExists(atPath: url.path),
           !url.path.contains("/.Trash/")
        {
            return true
        }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        return fm.fileExists(atPath: "/Applications/iTerm.app")
            || fm.fileExists(atPath: "\(home)/Applications/iTerm.app")
    }

    private func runInTerminal(_ command: String) {
        let preferITerm = Self.isITermInstalled()
        let iTermWasRunning = preferITerm && !NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.iTermBundleID
        ).isEmpty

        Task {
            if preferITerm {
                let iTermScript = Self.buildITermAppleScript(command: command, wasRunning: iTermWasRunning)
                if await Self.executeAppleScript(iTermScript) {
                    return
                }
            }
            let terminalScript = Self.buildTerminalAppleScript(command: command)
            _ = await Self.executeAppleScript(terminalScript)
        }
    }

    private static func escapeForAppleScript(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func buildITermAppleScript(command: String, wasRunning: Bool) -> String {
        let escaped = escapeForAppleScript(command)
        if wasRunning {
            return """
            tell application id "\(iTermBundleID)"
                set targetWindow to (create window with default profile)
                tell current session of targetWindow
                    write text "\(escaped)"
                end tell
                activate
            end tell
            """
        }
        return """
        tell application id "\(iTermBundleID)"
            set targetWindow to missing value
            try
                if (count of windows) = 1 then
                    set candidateWindow to current window
                    if candidateWindow is not missing value and not (is hotkey window of candidateWindow) and (count of tabs of candidateWindow) = 1 and (count of sessions of current tab of candidateWindow) = 1 then
                        set targetWindow to candidateWindow
                    end if
                end if
            end try
            if targetWindow is missing value then
                set targetWindow to (create window with default profile)
            end if
            tell current session of targetWindow
                write text "\(escaped)"
            end tell
            activate
        end tell
        """
    }

    private static func buildTerminalAppleScript(command: String) -> String {
        let escaped = escapeForAppleScript(command)
        return """
        tell application "Terminal"
            do script "\(escaped)"
            activate
        end tell
        """
    }

    private static func executeAppleScript(_ source: String) async -> Bool {
        let result = await SubprocessHelper.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/osascript"),
            arguments: ["-e", source],
            environment: nil,
            timeoutSeconds: 30
        )
        return !result.timedOut && result.exitCode == 0
    }
}
