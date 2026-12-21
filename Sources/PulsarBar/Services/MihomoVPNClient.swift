// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import CryptoKit
import Darwin
import Foundation

struct VPNRestartResult: Sendable {
    let ok: Bool
    let message: String?
    let error: String?
}

enum MihomoVPNClient {
    private enum SocketRPCOutcome {
        case response([String: Any])
        case unavailable
        case failure(String)
    }

    private enum DirectRestartOutcome: Sendable {
        case completed(VPNRestartResult)
        case unavailable
    }

    static func normalizedRoot(_ mihomoRoot: String) -> String {
        let trimmed = mihomoRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func socketPath(mihomoRoot: String) -> String {
        let normalized = normalizedRoot(mihomoRoot)
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let hexPrefix = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "/tmp/mihomo-vpn-\(getuid())-\(hexPrefix)/control.sock"
    }

    /// Strictly read-only query to a local Mihomo Unix socket RPC.
    /// Never launches, stops, or modifies the proxy or reads any secrets.
    static func fetchStatus(mihomoRoot: String) async -> VPNStatusSnapshot {
        let trimmed = mihomoRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return disconnectedSnapshot(now: Date(), error: nil)
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let path = socketPath(mihomoRoot: trimmed)
                continuation.resume(returning: querySocketSync(path: path))
            }
        }
    }

    /// Explicitly requested by the user: trigger `restart` on the local Mihomo engine
    /// to rescan nodes in the current region and switch to the best available node.
    static func restart(mihomoRoot: String) async -> VPNRestartResult {
        let trimmed = mihomoRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return VPNRestartResult(ok: false, message: nil, error: L10n.text("未配置本机 VPN 路径", "Local VPN path not configured"))
        }

        let root = normalizedRoot(trimmed)
        let path = socketPath(mihomoRoot: root)

        let outcome: DirectRestartOutcome = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let raw = sendSocketRPCSync(path: path, command: "restart", timeoutSeconds: 5)
                switch raw {
                case .response(let json):
                    continuation.resume(returning: .completed(parseActionReply(json)))
                case .failure(let msg):
                    continuation.resume(returning: .completed(VPNRestartResult(ok: false, message: nil, error: msg)))
                case .unavailable:
                    continuation.resume(returning: .unavailable)
                }
            }
        }

        switch outcome {
        case .completed(let result):
            return result
        case .unavailable:
            return await startEngineAndRestart(normalizedRoot: root)
        }
    }

    private static func startEngineAndRestart(normalizedRoot: String) async -> VPNRestartResult {
        let servicePy = URL(fileURLWithPath: normalizedRoot).appendingPathComponent("lib/service.py").path
        guard FileManager.default.fileExists(atPath: servicePy) else {
            return VPNRestartResult(ok: false, message: nil, error: L10n.text("未找到 Mihomo VPN 安装目录", "Mihomo VPN directory not found"))
        }

        let script = """
        import json, sys
        sys.path.insert(0, sys.argv[1] + '/lib')
        import service
        service.ensure_engine()
        reply = service.rpc('restart', timeout=5)
        print(json.dumps(reply, ensure_ascii=False))
        """

        let result = await SubprocessHelper.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/env"),
            arguments: ["python3", "-I", "-B", "-c", script, normalizedRoot],
            environment: CodexBarClient.buildSubprocessEnvironment(),
            timeoutSeconds: 12
        )

        if result.timedOut {
            return VPNRestartResult(ok: false, message: nil, error: L10n.text("启动后台引擎超时", "Starting VPN daemon timed out"))
        }

        let stdout = String(data: result.stdout, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let lastLine = stdout.components(separatedBy: .newlines).last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           let data = lastLine.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return parseActionReply(json)
        }

        let stderr = String(data: result.stderr, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firstLine = stderr.components(separatedBy: .newlines).first ?? ""
        let msg = firstLine.isEmpty ? L10n.text("无法启动 VPN 后台引擎", "Failed to start VPN daemon") : String(firstLine.prefix(120))
        return VPNRestartResult(ok: false, message: nil, error: msg)
    }

    private static func parseActionReply(_ json: [String: Any]) -> VPNRestartResult {
        if let err = json["error"] as? String, !err.isEmpty {
            return VPNRestartResult(ok: false, message: nil, error: err)
        }
        if (json["ok"] as? Bool) == true {
            return VPNRestartResult(ok: true, message: json["message"] as? String, error: nil)
        }
        return VPNRestartResult(ok: false, message: nil, error: L10n.text("VPN 后台返回异常响应", "Unexpected VPN daemon response"))
    }

    private static func querySocketSync(path: String) -> VPNStatusSnapshot {
        let now = Date()
        switch sendSocketRPCSync(path: path, command: "status", timeoutSeconds: 2) {
        case .unavailable:
            return disconnectedSnapshot(now: now, error: nil)
        case .failure(let msg):
            return disconnectedSnapshot(now: now, error: msg)
        case .response(let json):
            let phase = (json["phase"] as? String) ?? "Unknown"
            let region = json["region"] as? String
            let selected = json["selected"] as? String
            let delay = (json["delay"] as? NSNumber)?.doubleValue
            let liveLatency = (json["live_latency"] as? NSNumber)?.doubleValue
            let healthState: Bool? = json["health"] as? Bool
            let systemProxy = (json["system_proxy"] as? Bool) ?? false
            let autoEnabled = (json["auto_enabled"] as? Bool) ?? false
            let autoArmed = (json["auto_armed"] as? Bool) ?? false
            let up = (json["up"] as? NSNumber)?.intValue
            let down = (json["down"] as? NSNumber)?.intValue
            let connections = (json["connections"] as? NSNumber)?.intValue

            return VPNStatusSnapshot(
                isRunning: true,
                phase: phase,
                region: region,
                selectedNode: selected,
                delayMs: delay,
                liveLatencyMs: liveLatency,
                healthState: healthState,
                systemProxy: systemProxy,
                autoEnabled: autoEnabled,
                autoArmed: autoArmed,
                upBytesPerSec: up,
                downBytesPerSec: down,
                connections: connections,
                updatedAt: now,
                error: nil
            )
        }
    }

    private static func sendSocketRPCSync(path: String, command: String, timeoutSeconds: Int) -> SocketRPCOutcome {
        guard FileManager.default.fileExists(atPath: path) else {
            return .unavailable
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return .failure(L10n.text("socket 创建失败", "Failed to create socket"))
        }
        defer { Darwin.close(fd) }

        var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            return .failure(L10n.text("socket 路径过长", "Socket path too long"))
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (idx, b) in pathBytes.enumerated() {
                raw[idx] = b
            }
            raw[pathBytes.count] = 0
        }

        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connectRes = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, addrLen)
            }
        }
        guard connectRes == 0 else {
            return .unavailable
        }

        guard var payload = try? JSONSerialization.data(withJSONObject: ["command": command]) else {
            return .failure(L10n.text("RPC 编码失败", "RPC encode failed"))
        }
        payload.append(0x0A)

        let sent = payload.withUnsafeBytes { ptr in
            Darwin.send(fd, ptr.baseAddress, payload.count, 0)
        }
        guard sent == payload.count else {
            return .failure(L10n.text("RPC 发送失败", "RPC send failed"))
        }

        var responseData = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while responseData.count < 262_144 {
            let n = Darwin.recv(fd, &buffer, buffer.count, 0)
            if n <= 0 { break }
            responseData.append(buffer, count: n)
            if buffer[0..<n].contains(0x0A) { break }
        }

        guard !responseData.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any]
        else {
            return .failure(L10n.text("RPC 响应无效", "Invalid RPC response"))
        }

        return .response(json)
    }

    private static func disconnectedSnapshot(now: Date, error: String?) -> VPNStatusSnapshot {
        VPNStatusSnapshot(
            isRunning: false,
            phase: "Disconnected",
            region: nil,
            selectedNode: nil,
            delayMs: nil,
            liveLatencyMs: nil,
            healthState: nil,
            systemProxy: false,
            autoEnabled: false,
            autoArmed: false,
            upBytesPerSec: nil,
            downBytesPerSec: nil,
            connections: nil,
            updatedAt: now,
            error: error
        )
    }
}
