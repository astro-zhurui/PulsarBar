// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

struct RateWindowSnapshot: Equatable, Sendable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt: Date?
    let resetDescription: String?

    var remainingPercent: Double {
        max(0, min(100, 100.0 - usedPercent))
    }

    func displayPercent(showUsed: Bool) -> Double {
        let raw = showUsed ? usedPercent : remainingPercent
        return max(0, min(100, raw))
    }

    func roundedInt(showUsed: Bool) -> Int {
        Int(displayPercent(showUsed: showUsed).rounded())
    }
}

struct NamedWindowSnapshot: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let window: RateWindowSnapshot
}

struct ProviderUsageSnapshot: Equatable, Sendable {
    let providerId: String
    let source: String?
    let plan: String?
    let primaryLabel: String
    let secondaryLabel: String
    let primary: RateWindowSnapshot?
    let secondary: RateWindowSnapshot?
    let tertiary: RateWindowSnapshot?
    let extraWindows: [NamedWindowSnapshot]
    let updatedAt: Date
    let error: String?

    var hasData: Bool {
        primary != nil || secondary != nil || !extraWindows.isEmpty
    }

    var sessionWindow: RateWindowSnapshot? {
        if let p = primary, p.windowMinutes == 300 { return p }
        if let s = secondary, s.windowMinutes == 300 { return s }
        return primary
    }

    var weeklyWindow: RateWindowSnapshot? {
        if let s = secondary, s.windowMinutes == 10080 { return s }
        if let p = primary, p.windowMinutes == 10080 { return p }
        return secondary
    }

    func extraWindow(id: String) -> NamedWindowSnapshot? {
        extraWindows.first { $0.id == id }
    }

    /// Lowest remaining percent across displayed primary metrics for severity coloring.
    func minimumRemainingPercent() -> Double? {
        if providerId == "antigravity" {
            let candidates = [
                extraWindow(id: "antigravity-quota-summary-gemini-5h")?.window.remainingPercent,
                extraWindow(id: "antigravity-quota-summary-gemini-weekly")?.window.remainingPercent,
            ].compactMap { $0 }
            if let minVal = candidates.min() { return minVal }
        }
        return [primary?.remainingPercent, secondary?.remainingPercent].compactMap { $0 }.min()
    }
}

struct VPNStatusSnapshot: Equatable, Sendable {
    let isRunning: Bool
    let phase: String
    let region: String?
    let selectedNode: String?
    let delayMs: Double?
    let liveLatencyMs: Double?
    let healthState: Bool?
    let systemProxy: Bool
    let autoEnabled: Bool
    let autoArmed: Bool
    let upBytesPerSec: Int?
    let downBytesPerSec: Int?
    let connections: Int?
    let updatedAt: Date
    let error: String?

    var isHealthy: Bool {
        healthState == true
    }

    var isHealthPending: Bool {
        isConnected && healthState == nil
    }

    var isConnected: Bool {
        isRunning && phase.lowercased() == "connected"
    }

    var isTransitioning: Bool {
        guard isRunning else { return false }
        let lower = phase.lowercased()
        return lower == "restarting"
            || lower == "preparing"
            || lower == "switching"
            || lower == "enabling system proxies"
            || lower.hasPrefix("scanning")
    }

    var localizedStatusText: String {
        guard isRunning else { return L10n.text("未连接（后台未运行）", "Disconnected (daemon stopped)") }
        let lower = phase.lowercased()
        if lower == "restarting" || lower == "preparing" {
            return L10n.text("正在重启并重扫节点…", "Restarting & scanning nodes…")
        }
        if lower.hasPrefix("scanning") {
            if lower.contains("japan") { return L10n.text("正在扫描日本节点…", "Scanning Japan nodes…") }
            if lower.contains("usa") { return L10n.text("正在扫描美国节点…", "Scanning USA nodes…") }
            return L10n.text("正在扫描可用节点…", "Scanning available nodes…")
        }
        if lower == "switching" {
            return L10n.text("正在切换最优节点…", "Switching to fastest node…")
        }
        if lower == "enabling system proxies" {
            return L10n.text("正在启用系统代理…", "Enabling system proxy…")
        }
        if lower == "stopped" {
            return L10n.text("已手动停止", "Stopped manually")
        }
        if lower == "idle" {
            return L10n.text("未连接（空闲）", "Disconnected (idle)")
        }
        return L10n.text("状态：\(phase)", "Status: \(phase)")
    }

    var effectiveLatencyMs: Int? {
        if let live = liveLatencyMs, live > 0 { return Int(live.rounded()) }
        if let d = delayMs, d > 0 { return Int(d.rounded()) }
        return nil
    }

    var shortNodeName: String {
        guard let raw = selectedNode, !raw.isEmpty else { return "--" }
        var cleaned = raw
        if let idx = cleaned.firstIndex(of: "[") {
            cleaned = String(cleaned[..<idx])
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw : cleaned
    }
}

struct RemoteVPNStatusSnapshot: Equatable, Sendable {
    let isActive: Bool
    let region: String?
    let selectedNode: String?
    let latencyMs: Int?
    let isHealthy: Bool
    let autoEnabled: Bool
    let manualStop: Bool
    let paused: Bool
    let note: String?

    var shortNodeName: String {
        guard let raw = selectedNode, !raw.isEmpty else { return "--" }
        var cleaned = raw
        if let idx = cleaned.firstIndex(of: "[") {
            cleaned = String(cleaned[..<idx])
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw : cleaned
    }
}

struct GPUDeviceSnapshot: Equatable, Identifiable, Sendable {
    let index: Int
    let name: String
    let utilizationPercent: Double
    let memoryUsedMB: Int
    let memoryTotalMB: Int
    let temperatureC: Int?

    var id: Int { index }

    var shortName: String {
        var cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["NVIDIA GeForce ", "NVIDIA Tesla ", "NVIDIA RTX ", "NVIDIA ", "Tesla "] {
            if cleaned.hasPrefix(prefix) {
                cleaned = String(cleaned.dropFirst(prefix.count))
                if prefix == "NVIDIA RTX " {
                    cleaned = "RTX " + cleaned
                }
                break
            }
        }
        return cleaned.isEmpty ? name : cleaned
    }

    var memoryUsedGBText: String {
        Self.formatGB(memoryUsedMB)
    }

    var memoryTotalGBText: String {
        Self.formatGB(memoryTotalMB)
    }

    static func formatGB(_ mb: Int) -> String {
        let gb = Double(mb) / 1024.0
        if gb >= 10 || abs(gb.rounded() - gb) < 0.05 {
            return String(format: "%.0f", gb)
        }
        return String(format: "%.1f", gb)
    }
}

struct ServerStatusSnapshot: Equatable, Sendable {
    let serverId: String
    let isOnline: Bool
    let load1: Double?
    let load5: Double?
    let load15: Double?
    let cores: Int?
    let cpuUserPercent: Double?
    let cpuSysPercent: Double?
    let gpus: [GPUDeviceSnapshot]
    let memUsedMB: Int?
    let memTotalMB: Int?
    let diskUsedPercent: Int?
    let diskAvail: String?
    let uptimeText: String?
    let userProcessCount: Int?
    let remoteVPN: RemoteVPNStatusSnapshot?
    let updatedAt: Date
    let error: String?

    var memPercent: Int? {
        guard let u = memUsedMB, let t = memTotalMB, t > 0 else { return nil }
        return Int((Double(u) / Double(t) * 100.0).rounded())
    }

    var cpuTotalPercent: Double? {
        if cpuUserPercent != nil || cpuSysPercent != nil {
            return min(100.0, max(0.0, (cpuUserPercent ?? 0) + (cpuSysPercent ?? 0)))
        }
        if let l1 = load1, let c = cores, c > 0 {
            return min(100.0, max(0.0, l1 / Double(c) * 100.0))
        }
        return nil
    }

    var cpuLoadPercent: Int? {
        if let total = cpuTotalPercent {
            return Int(total.rounded())
        }
        return nil
    }

    var gpuAverageUtilization: Double? {
        guard !gpus.isEmpty else { return nil }
        let sum = gpus.reduce(0.0) { $0 + $1.utilizationPercent }
        return min(100.0, max(0.0, sum / Double(gpus.count)))
    }

    var gpuTotalMemoryUsedMB: Int {
        gpus.reduce(0) { $0 + $1.memoryUsedMB }
    }

    var gpuTotalMemoryTotalMB: Int {
        gpus.reduce(0) { $0 + $1.memoryTotalMB }
    }

    var gpuHeaderSummary: String? {
        guard let first = gpus.first else { return nil }
        let allSame = gpus.allSatisfy { $0.shortName == first.shortName }
        if allSame {
            let model = first.shortName.count <= 14 ? first.shortName : String(first.shortName.prefix(14))
            return "\(gpus.count)×\(model)"
        }
        return "\(gpus.count) GPU"
    }

    var memUsedGB: String {
        guard let u = memUsedMB else { return "--" }
        return String(format: "%.0f", Double(u) / 1024.0)
    }

    var memTotalGB: String {
        guard let t = memTotalMB else { return "--" }
        return String(format: "%.0f", Double(t) / 1024.0)
    }

    func updatingRemoteVPN(_ vpn: RemoteVPNStatusSnapshot?, updatedAt: Date = Date()) -> ServerStatusSnapshot {
        ServerStatusSnapshot(
            serverId: serverId,
            isOnline: isOnline,
            load1: load1,
            load5: load5,
            load15: load15,
            cores: cores,
            cpuUserPercent: cpuUserPercent,
            cpuSysPercent: cpuSysPercent,
            gpus: gpus,
            memUsedMB: memUsedMB,
            memTotalMB: memTotalMB,
            diskUsedPercent: diskUsedPercent,
            diskAvail: diskAvail,
            uptimeText: uptimeText,
            userProcessCount: userProcessCount,
            remoteVPN: vpn,
            updatedAt: updatedAt,
            error: error
        )
    }
}

enum MemoryPressureLevel: String, Equatable, Sendable {
    case normal
    case warning
    case critical

    var localizedLabel: String {
        switch self {
        case .normal: return L10n.text("正常", "Normal")
        case .warning: return L10n.text("偏高", "Warning")
        case .critical: return L10n.text("紧张", "Critical")
        }
    }
}

struct LocalSystemSnapshot: Equatable, Sendable {
    let chipName: String
    let cores: Int
    let cpuUserPercent: Double
    let cpuSysPercent: Double
    let load1: Double?
    let load5: Double?
    let load15: Double?
    let memUsedBytes: UInt64
    let memTotalBytes: UInt64
    let memAppBytes: UInt64
    let memWiredBytes: UInt64
    let memCompressedBytes: UInt64
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64
    let memoryPressure: MemoryPressureLevel
    let netInterfaceName: String
    let netDownBytesPerSec: Double
    let netUpBytesPerSec: Double
    let diskReadBytesPerSec: Double
    let diskWriteBytesPerSec: Double
    let diskUsedPercent: Int?
    let diskAvail: String?
    let netDownHistory: [Double]
    let netUpHistory: [Double]
    let diskReadHistory: [Double]
    let diskWriteHistory: [Double]
    let updatedAt: Date

    var cpuTotalPercent: Double {
        min(100.0, max(0.0, cpuUserPercent + cpuSysPercent))
    }

    var cpuIntPercent: Int {
        Int(cpuTotalPercent.rounded())
    }

    var memPercent: Int {
        guard memTotalBytes > 0 else { return 0 }
        return min(100, max(0, Int((Double(memUsedBytes) / Double(memTotalBytes) * 100.0).rounded())))
    }

    var memUsedGBValue: Double {
        Double(memUsedBytes) / 1_073_741_824.0
    }

    var memTotalGBValue: Double {
        Double(memTotalBytes) / 1_073_741_824.0
    }

    var memUsedGBText: String {
        Self.formatGB(memUsedBytes)
    }

    var memTotalGBText: String {
        String(format: "%.0f", memTotalGBValue)
    }

    var swapUsedGBText: String {
        let gb = Double(swapUsedBytes) / 1_073_741_824.0
        if gb < 0.05 { return "0G" }
        if gb < 10 { return String(format: "%.1fG", gb) }
        return String(format: "%.0fG", gb)
    }

    static func formatGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 10 {
            return String(format: "%.1f", gb)
        }
        return String(format: "%.1f", gb)
    }

    static func formatGBShort(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 10 {
            return String(format: "%.0f", gb)
        }
        return String(format: "%.1f", gb)
    }
}

enum ByteRateFormatter {
    /// Compact menu bar rate string with explicit `/s` units: `0K/s`, `420B/s`, `1.2K/s`, `42M/s`, `1.4G/s`.
    /// Max length is strictly bounded to 6 ASCII chars so fixed-width columns never jitter.
    static func menuBarCompact(_ bytesPerSec: Double) -> String {
        let v = max(0, bytesPerSec)
        if v < 10 { return "0K/s" }
        if v < 1000 { return "\(Int(v.rounded()))B/s" }
        let kb = v / 1024.0
        if kb < 9.95 { return String(format: "%.1fK/s", kb) }
        if kb < 999.5 { return "\(Int(kb.rounded()))K/s" }
        let mb = v / (1024.0 * 1024.0)
        if mb < 9.95 { return String(format: "%.1fM/s", mb) }
        if mb < 999.5 { return "\(Int(mb.rounded()))M/s" }
        let gb = v / (1024.0 * 1024.0 * 1024.0)
        return String(format: "%.1fG/s", gb)
    }

    /// Full popover card rate string: `0 KB/s`, `320 KB/s`, `14.8 MB/s`, `1.24 GB/s`.
    static func popoverFull(_ bytesPerSec: Double) -> String {
        let v = max(0, bytesPerSec)
        if v < 10 { return "0 KB/s" }
        if v < 999.5 { return "\(Int(v.rounded())) B/s" }
        let kb = v / 1024.0
        if kb < 9.95 { return String(format: "%.1f KB/s", kb) }
        if kb < 999.5 { return "\(Int(kb.rounded())) KB/s" }
        let mb = v / (1024.0 * 1024.0)
        if mb < 9.95 { return String(format: "%.1f MB/s", mb) }
        if mb < 999.5 { return "\(Int(mb.rounded())) MB/s" }
        let gb = v / (1024.0 * 1024.0 * 1024.0)
        return String(format: "%.2f GB/s", gb)
    }
}

enum TemplateEngine {
    static func formatCountdown(to date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let seconds = Int(date.timeIntervalSince(now))
        guard seconds > 0 else { return "" }
        if seconds < 60 { return "<1m" }
        let totalMinutes = (seconds + 30) / 60
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return hours > 0 ? "\(days)d\(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours)h\(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    static func renderProvider(
        template: String,
        snapshot: ProviderUsageSnapshot?,
        showUsed: Bool,
        now: Date = Date()
    ) -> String {
        guard let snapshot, snapshot.hasData else {
            return snapshot?.error != nil ? "!" : "…"
        }

        func pct(_ w: RateWindowSnapshot?) -> String {
            guard let w else { return "--" }
            return "\(w.roundedInt(showUsed: showUsed))"
        }

        func rst(_ w: RateWindowSnapshot?) -> String {
            formatCountdown(to: w?.resetsAt, now: now)
        }

        let g5h = snapshot.extraWindow(id: "antigravity-quota-summary-gemini-5h")?.window
        let gw = snapshot.extraWindow(id: "antigravity-quota-summary-gemini-weekly")?.window
        let c5h = snapshot.extraWindow(id: "antigravity-quota-summary-3p-5h")?.window
        let cw = snapshot.extraWindow(id: "antigravity-quota-summary-3p-weekly")?.window

        var vars: [String: String] = [
            "primary": pct(snapshot.primary),
            "secondary": pct(snapshot.secondary),
            "tertiary": pct(snapshot.tertiary),
            "session": pct(snapshot.sessionWindow),
            "weekly": pct(snapshot.weeklyWindow),
            "primary_reset": rst(snapshot.primary),
            "secondary_reset": rst(snapshot.secondary),
            "session_reset": rst(snapshot.sessionWindow),
            "weekly_reset": rst(snapshot.weeklyWindow),
            "plan": snapshot.plan ?? "",
            "gemini_5h": pct(g5h ?? snapshot.sessionWindow),
            "gemini_w": pct(gw ?? snapshot.primary),
            "gemini_weekly": pct(gw ?? snapshot.primary),
            "claude_5h": pct(c5h ?? snapshot.secondary),
            "3p_5h": pct(c5h ?? snapshot.secondary),
            "claude_w": pct(cw),
            "claude_weekly": pct(cw),
            "3p_weekly": pct(cw),
            "gemini_5h_reset": rst(g5h),
            "gemini_w_reset": rst(gw),
            "claude_5h_reset": rst(c5h),
            "claude_w_reset": rst(cw),
        ]

        for extra in snapshot.extraWindows {
            vars["extra:\(extra.id)"] = pct(extra.window)
            vars["extra_reset:\(extra.id)"] = rst(extra.window)
        }

        return applyTemplate(template, variables: vars)
    }

    static func renderVPN(template: String, status: VPNStatusSnapshot?) -> String {
        guard let status else { return "VPN …" }
        guard status.isConnected else {
            return status.isRunning ? status.phase : "VPN OFF"
        }
        let region = status.region ?? "--"
        let vars: [String: String] = [
            "phase": status.phase,
            "region": region.lowercased(),
            "region_upper": region.uppercased(),
            "node": status.selectedNode ?? "--",
            "node_short": status.shortNodeName,
            "latency_ms": status.effectiveLatencyMs.map(String.init) ?? "--",
            "delay_ms": status.delayMs.map { "\(Int($0.rounded()))" } ?? "--",
            "proxy": status.systemProxy ? "ON" : "OFF",
            "health": status.isHealthy ? "OK" : "ERR",
            "health_icon": status.isHealthy ? "●" : "○",
        ]
        return applyTemplate(template, variables: vars)
    }

    static func renderServer(template: String, status: ServerStatusSnapshot?, name: String) -> String {
        guard let status else { return "\(name) …" }
        guard status.isOnline else { return "\(name) OFF" }
        let vars: [String: String] = [
            "name": name,
            "load1": status.load1.map { String(format: "%.1f", $0) } ?? "--",
            "load5": status.load5.map { String(format: "%.1f", $0) } ?? "--",
            "load15": status.load15.map { String(format: "%.1f", $0) } ?? "--",
            "cores": status.cores.map(String.init) ?? "--",
            "cpu_pct": status.cpuLoadPercent.map(String.init) ?? "--",
            "mem_used_gb": status.memUsedGB,
            "mem_total_gb": status.memTotalGB,
            "mem_pct": status.memPercent.map(String.init) ?? "--",
            "disk_pct": status.diskUsedPercent.map(String.init) ?? "--",
            "disk_avail": status.diskAvail ?? "--",
            "my_procs": status.userProcessCount.map(String.init) ?? "--",
            "status": "ON",
        ]
        return applyTemplate(template, variables: vars)
    }

    static func renderMerged(
        config: PulsarBarConfig,
        providers: [String: ProviderUsageSnapshot],
        vpn: VPNStatusSnapshot?,
        servers: [String: ServerStatusSnapshot],
        now: Date = Date()
    ) -> String {
        var vars: [String: String] = [:]
        for p in config.providers where p.enabled {
            vars[p.id] = renderProvider(
                template: p.mergedSegment,
                snapshot: providers[p.id],
                showUsed: config.showUsedPercent,
                now: now
            )
        }
        if config.vpn.enabled {
            vars["vpn"] = renderVPN(template: config.vpn.mergedSegment, status: vpn)
        }
        for s in config.servers where s.enabled {
            vars[s.id] = renderServer(template: s.mergedSegment, status: servers[s.id], name: s.name)
        }
        let rendered = applyTemplate(config.mergedFormat, variables: vars)
        return rendered.isEmpty ? "PulsarBar" : rendered
    }

    static func applyTemplate(_ template: String, variables: [String: String]) -> String {
        var result = template
        for (key, value) in variables {
            result = result.replacingOccurrences(of: "{\(key)}", with: value)
        }
        // Collapse repeated spaces caused by optional empty tokens (e.g. empty reset countdown)
        while result.contains("   ") {
            result = result.replacingOccurrences(of: "   ", with: "  ")
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
