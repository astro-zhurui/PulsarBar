// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

struct RemoteVPNRestartResult: Sendable {
    let ok: Bool
    let snapshot: RemoteVPNStatusSnapshot?
    let error: String?
}

/// Persistent SSH stream that emits 1-second server telemetry lines while the popover is open,
/// and terminates cleanly the instant `stop()` is called.
final class ServerLiveStreamHandle: @unchecked Sendable {
    private let server: ServerItemConfig
    private let onSnapshot: @Sendable (ServerStatusSnapshot) -> Void
    private let onEnded: @Sendable (String?) -> Void

    private let lock = NSLock()
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stopped = false

    init(
        server: ServerItemConfig,
        onSnapshot: @escaping @Sendable (ServerStatusSnapshot) -> Void,
        onEnded: @escaping @Sendable (String?) -> Void
    ) {
        self.server = server
        self.onSnapshot = onSnapshot
        self.onEnded = onEnded
    }

    func start() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.runLoop()
        }
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let proc = process
        let inHandle = stdinHandle
        stdinHandle = nil
        lock.unlock()

        try? inHandle?.close()
        if let proc, proc.isRunning {
            proc.terminate()
            let pid = proc.processIdentifier
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                if proc.isRunning {
                    kill(pid, SIGKILL)
                }
            }
        }
    }

    private func isStopped() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    private func runLoop() {
        if isStopped() { return }

        let remoteCmd = ServerSSHClient.buildTelemetryRemoteCommand(server: server, streamMode: true)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        proc.arguments = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=4",
            "-o", "ServerAliveInterval=5",
            "-o", "ServerAliveCountMax=3",
            server.sshHost,
            remoteCmd,
        ]
        proc.environment = CodexBarClient.buildSubprocessEnvironment()

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        lock.lock()
        if stopped {
            lock.unlock()
            try? inPipe.fileHandleForWriting.close()
            try? outPipe.fileHandleForReading.close()
            try? errPipe.fileHandleForReading.close()
            return
        }
        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        lock.unlock()

        do {
            try proc.run()
        } catch {
            let msg = error.localizedDescription
            if !isStopped() {
                onEnded(msg)
            }
            return
        }

        // Drain stderr concurrently so the SSH process can never block on a full stderr buffer.
        let errBox = StreamErrorBox()
        let errGroup = DispatchGroup()
        errGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            if let text = String(data: data, encoding: .utf8) {
                errBox.set(text)
            }
            errGroup.leave()
        }

        // Stream stdout line by line as frames arrive every ~1 second.
        let reader = outPipe.fileHandleForReading
        var buffer = Data()
        while !isStopped() {
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)

            while let newlineIdx = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer.subdata(in: 0..<newlineIdx)
                buffer.removeSubrange(0...newlineIdx)
                guard !isStopped(),
                      let line = String(data: lineData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      line.hasPrefix("STATS=")
                else {
                    continue
                }
                let jsonStr = String(line.dropFirst(6))
                if let snap = ServerSSHClient.parseTelemetryJSON(jsonStr, serverId: server.id, now: Date()) {
                    onSnapshot(snap)
                }
            }
        }

        proc.waitUntilExit()
        _ = errGroup.wait(timeout: .now() + 1.0)

        lock.lock()
        let wasStopped = stopped
        self.process = nil
        if let h = stdinHandle {
            try? h.close()
            stdinHandle = nil
        }
        lock.unlock()

        if !wasStopped {
            let errText = errBox.get().trimmingCharacters(in: .whitespacesAndNewlines)
            let firstLine = errText.components(separatedBy: .newlines).first
            onEnded(firstLine?.isEmpty == false ? String(firstLine!.prefix(120)) : nil)
        }
    }
}

private final class StreamErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""

    func set(_ text: String) {
        lock.lock()
        value = text
        lock.unlock()
    }

    func get() -> String {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

enum ServerSSHClient {
    static func fetchStatus(server: ServerItemConfig) async -> ServerStatusSnapshot {
        let now = Date()
        let remoteCmd = buildTelemetryRemoteCommand(server: server, streamMode: false)

        let result = await SubprocessHelper.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/ssh"),
            arguments: [
                "-o", "BatchMode=yes",
                "-o", "ConnectTimeout=4",
                "-o", "ServerAliveInterval=3",
                "-o", "ServerAliveCountMax=1",
                server.sshHost,
                remoteCmd,
            ],
            environment: CodexBarClient.buildSubprocessEnvironment(),
            timeoutSeconds: 10
        )

        guard !result.timedOut, result.exitCode == 0,
              let stdout = String(data: result.stdout, encoding: .utf8)
        else {
            let errText = result.timedOut
                ? L10n.text("SSH 超时", "SSH timed out")
                : (String(data: result.stderr, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? L10n.text("离线或不可达", "Offline or unreachable"))
            return offlineSnapshot(serverId: server.id, now: now, error: errText)
        }

        for rawLine in stdout.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("STATS=") {
                let jsonStr = String(line.dropFirst(6))
                if let snap = parseTelemetryJSON(jsonStr, serverId: server.id, now: now) {
                    return snap
                }
            }
        }

        return offlineSnapshot(serverId: server.id, now: now, error: L10n.text("服务器返回数据无效", "Invalid server telemetry"))
    }

    static func startLiveStream(
        server: ServerItemConfig,
        onSnapshot: @escaping @Sendable (ServerStatusSnapshot) -> Void,
        onEnded: @escaping @Sendable (String?) -> Void
    ) -> ServerLiveStreamHandle {
        let handle = ServerLiveStreamHandle(server: server, onSnapshot: onSnapshot, onEnded: onEnded)
        handle.start()
        return handle
    }

    /// Unified Python collector for both single-shot (60s background) and 1s live-stream modes.
    /// Reads /proc/stat delta for real CPU user/sys %, /proc/meminfo for actual used RAM,
    /// optional nvidia-smi GPUs (hidden when absent), and refreshes disk/procs/remoteVPN every 5s.
    static func buildTelemetryRemoteCommand(server: ServerItemConfig, streamMode: Bool) -> String {
        let diskArg = sanitizeSingleQuotedArg(server.diskPath ?? "")
        let vpnRoot = sanitizeSingleQuotedArg(server.mihomoRoot ?? "")
        let modeArg = streamMode ? "stream" : "once"

        return """
        XDG_RUNTIME_DIR="/run/user/$(id -u)" python3 -I -B -u -c '
        import json, os, select, shutil, signal, subprocess, sys, time

        disk_path = sys.argv[1]
        vpn_root = sys.argv[2]
        stream_mode = (sys.argv[3] == "stream")

        stop = False
        def _handle_sig(_s, _f):
            global stop
            stop = True
        signal.signal(signal.SIGTERM, _handle_sig)
        signal.signal(signal.SIGINT, _handle_sig)

        def read_cpu():
            with open("/proc/stat", "r") as f:
                parts = f.readline().split()
            nums = [int(x) for x in parts[1:9]]
            while len(nums) < 8:
                nums.append(0)
            user_t = nums[0] + nums[1]
            sys_t = nums[2] + nums[5] + nums[6] + nums[7]
            total_t = sum(nums)
            return user_t, sys_t, total_t

        def read_load():
            try:
                with open("/proc/loadavg", "r") as f:
                    p = f.readline().split()
                return [float(p[0]), float(p[1]), float(p[2])]
            except Exception:
                return None

        def read_mem():
            m = {}
            try:
                with open("/proc/meminfo", "r") as f:
                    for line in f:
                        if ":" not in line:
                            continue
                        k, v = line.split(":", 1)
                        m[k] = int(v.strip().split()[0])
                total_kb = m.get("MemTotal", 0)
                if "MemAvailable" in m:
                    used_kb = max(0, total_kb - m["MemAvailable"])
                else:
                    avail_kb = m.get("MemFree", 0) + m.get("Buffers", 0) + m.get("Cached", 0) + m.get("SReclaimable", 0)
                    used_kb = max(0, total_kb - avail_kb)
                return used_kb // 1024, total_kb // 1024
            except Exception:
                return None, None

        nvidia_smi = shutil.which("nvidia-smi")
        def read_gpus():
            if not nvidia_smi:
                return []
            try:
                r = subprocess.run(
                    [nvidia_smi, "--query-gpu=index,name,utilization.gpu,memory.used,memory.total,temperature.gpu", "--format=csv,noheader,nounits"],
                    capture_output=True, text=True, timeout=2
                )
                if r.returncode != 0:
                    return []
                out = []
                for line in r.stdout.splitlines():
                    cols = [c.strip() for c in line.split(",")]
                    if len(cols) < 5:
                        continue
                    def _float(s):
                        try: return float(s)
                        except Exception: return 0.0
                    def _int(s):
                        try: return int(round(float(s)))
                        except Exception: return 0
                    temp = None
                    if len(cols) >= 6:
                        try: temp = int(round(float(cols[5])))
                        except Exception: temp = None
                    out.append({
                        "index": _int(cols[0]),
                        "name": cols[1],
                        "util": round(_float(cols[2]), 1),
                        "mem_used": _int(cols[3]),
                        "mem_total": _int(cols[4]),
                        "temp": temp,
                    })
                return out
            except Exception:
                return []

        def read_disk():
            if not disk_path:
                return None, None
            try:
                r = subprocess.run(["df", "-Ph", disk_path], capture_output=True, text=True, timeout=3)
                lines = r.stdout.splitlines()
                if r.returncode == 0 and len(lines) >= 2:
                    cols = lines[1].split()
                    if len(cols) >= 5:
                        pct = int(cols[4].rstrip("%"))
                        return pct, cols[3]
            except Exception:
                pass
            return None, None

        my_uid = os.getuid()
        def read_procs():
            try:
                r = subprocess.run(["ps", "-u", str(my_uid), "--no-headers"], capture_output=True, text=True, timeout=3)
                if r.returncode == 0:
                    cnt = len([ln for ln in r.stdout.splitlines() if ln.strip()])
                    return max(0, cnt - 1) if stream_mode else cnt
            except Exception:
                pass
            return None

        control_mod = None
        if vpn_root:
            try:
                sys.path.insert(0, vpn_root + "/lib")
                import control as _ctrl
                control_mod = _ctrl
            except Exception:
                control_mod = None

        def read_vpn():
            if control_mod is None:
                return None
            try:
                s = control_mod.snapshot()
                return {
                    "active": bool(s.get("active")),
                    "region": s.get("region"),
                    "node": s.get("node"),
                    "latency_ms": s.get("latency_ms"),
                    "health": bool(s.get("health")),
                    "auto": bool(s.get("auto")),
                    "manual_stop": bool(s.get("manual_stop")),
                    "paused": bool(s.get("paused")),
                    "note": s.get("note"),
                }
            except Exception:
                return None

        def wait_or_eof(seconds):
            end = time.monotonic() + max(0.0, seconds)
            while not stop:
                rem = end - time.monotonic()
                if rem <= 0:
                    return True
                try:
                    ready, _, _ = select.select([sys.stdin], [], [], min(rem, 0.25))
                    if ready:
                        data = os.read(0, 64)
                        if not data:
                            return False
                except Exception:
                    return False
            return False

        cores = os.cpu_count()
        prev_cpu = read_cpu()
        if not stream_mode:
            time.sleep(0.2)
        else:
            if not wait_or_eof(0.2):
                sys.exit(0)

        cached_disk = (None, None)
        cached_procs = None
        cached_vpn = None
        started_at = time.monotonic()
        tick = 0

        while not stop:
            loop_t0 = time.monotonic()
            cur_cpu = read_cpu()
            dt_tot = cur_cpu[2] - prev_cpu[2]
            if dt_tot > 0:
                cpu_u = round(100.0 * max(0, cur_cpu[0] - prev_cpu[0]) / dt_tot, 1)
                cpu_s = round(100.0 * max(0, cur_cpu[1] - prev_cpu[1]) / dt_tot, 1)
            else:
                cpu_u, cpu_s = 0.0, 0.0
            prev_cpu = cur_cpu

            mem_used, mem_total = read_mem()
            load = read_load()
            gpus = read_gpus()
            if tick == 0 or (tick % 5 == 0):
                cached_disk = read_disk()
                cached_procs = read_procs()
                cached_vpn = read_vpn()

            payload = {
                "cores": cores,
                "load": load,
                "cpu_user": cpu_u,
                "cpu_sys": cpu_s,
                "gpus": gpus,
                "mem_used_mb": mem_used,
                "mem_total_mb": mem_total,
                "disk_pct": cached_disk[0],
                "disk_avail": cached_disk[1],
                "procs": cached_procs,
                "vpn": cached_vpn,
            }
            try:
                print("STATS=" + json.dumps(payload, ensure_ascii=False), flush=True)
            except BrokenPipeError:
                break

            if not stream_mode:
                break
            tick += 1
            if time.monotonic() - started_at > 1800:
                break
            elapsed = time.monotonic() - loop_t0
            if not wait_or_eof(max(0.15, 1.0 - elapsed)):
                break
        ' '\(diskArg)' '\(vpnRoot)' '\(modeArg)'
        """
    }

    static func parseTelemetryJSON(_ jsonStr: String, serverId: String, now: Date) -> ServerStatusSnapshot? {
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        let cores = (obj["cores"] as? NSNumber)?.intValue
        var load1: Double?
        var load5: Double?
        var load15: Double?
        if let loadArr = obj["load"] as? [Any], loadArr.count >= 3 {
            load1 = (loadArr[0] as? NSNumber)?.doubleValue
            load5 = (loadArr[1] as? NSNumber)?.doubleValue
            load15 = (loadArr[2] as? NSNumber)?.doubleValue
        }

        let cpuUser = (obj["cpu_user"] as? NSNumber)?.doubleValue
        let cpuSys = (obj["cpu_sys"] as? NSNumber)?.doubleValue
        let memUsedMB = (obj["mem_used_mb"] as? NSNumber)?.intValue
        let memTotalMB = (obj["mem_total_mb"] as? NSNumber)?.intValue
        let diskPct = (obj["disk_pct"] as? NSNumber)?.intValue
        let diskAvail = obj["disk_avail"] as? String
        let procs = (obj["procs"] as? NSNumber)?.intValue

        var gpus: [GPUDeviceSnapshot] = []
        if let rawGPUs = obj["gpus"] as? [[String: Any]] {
            for item in rawGPUs {
                let idx = (item["index"] as? NSNumber)?.intValue ?? gpus.count
                let name = (item["name"] as? String) ?? "GPU \(idx)"
                let util = (item["util"] as? NSNumber)?.doubleValue ?? 0
                let used = (item["mem_used"] as? NSNumber)?.intValue ?? 0
                let total = (item["mem_total"] as? NSNumber)?.intValue ?? 0
                let temp = (item["temp"] as? NSNumber)?.intValue
                gpus.append(
                    GPUDeviceSnapshot(
                        index: idx,
                        name: name,
                        utilizationPercent: util,
                        memoryUsedMB: used,
                        memoryTotalMB: total,
                        temperatureC: temp
                    )
                )
            }
        }

        var remoteVPN: RemoteVPNStatusSnapshot?
        if let vpnObj = obj["vpn"] as? [String: Any] {
            remoteVPN = parseRemoteVPN(vpnObj)
        }

        return ServerStatusSnapshot(
            serverId: serverId,
            isOnline: true,
            load1: load1,
            load5: load5,
            load15: load15,
            cores: cores,
            cpuUserPercent: cpuUser,
            cpuSysPercent: cpuSys,
            gpus: gpus,
            memUsedMB: memUsedMB,
            memTotalMB: memTotalMB,
            diskUsedPercent: diskPct,
            diskAvail: diskAvail,
            uptimeText: nil,
            userProcessCount: procs,
            remoteVPN: remoteVPN,
            updatedAt: now,
            error: nil
        )
    }

    /// Explicitly requested by the user: restart remote Mihomo VPN service,
    /// rescan nodes in the current region, run an HTTPS health probe, and return the fresh snapshot.
    static func restartRemoteVPN(server: ServerItemConfig) async -> RemoteVPNRestartResult {
        let safeVpnRoot = sanitizeSingleQuotedArg(server.mihomoRoot ?? "")
        guard !safeVpnRoot.isEmpty else {
            return RemoteVPNRestartResult(ok: false, snapshot: nil, error: L10n.text("未配置远程 VPN 路径", "Remote VPN path not configured"))
        }

        let remoteCmd = """
        XDG_RUNTIME_DIR="/run/user/$(id -u)" python3 -I -B -c '
        import json, sys
        try:
            sys.path.insert(0, sys.argv[1] + "/lib")
            import control
            control.restart_proxy()
            state = control.load_state()
            region = state.get("region") or "jp"
            try:
                control.scan_region(region)
            except Exception:
                pass
            ok, latency = control.probe_https()
            control.record_health(ok, latency)
            s = control.snapshot()
            out = {
                "ok": True,
                "vpn": {
                    "active": bool(s.get("active")),
                    "region": s.get("region"),
                    "node": s.get("node"),
                    "latency_ms": s.get("latency_ms"),
                    "health": bool(s.get("health")),
                    "auto": bool(s.get("auto")),
                    "manual_stop": bool(s.get("manual_stop")),
                    "paused": bool(s.get("paused")),
                    "note": s.get("note"),
                },
            }
            print("VPNRESTART=" + json.dumps(out, ensure_ascii=False))
        except Exception as e:
            msg = str(e).splitlines()[0][:160] if str(e) else type(e).__name__
            print("VPNRESTART=" + json.dumps({"ok": False, "error": msg}, ensure_ascii=False))
        ' '\(safeVpnRoot)'
        """

        let result = await SubprocessHelper.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/ssh"),
            arguments: [
                "-o", "BatchMode=yes",
                "-o", "ConnectTimeout=5",
                "-o", "ServerAliveInterval=5",
                "-o", "ServerAliveCountMax=3",
                server.sshHost,
                remoteCmd,
            ],
            environment: CodexBarClient.buildSubprocessEnvironment(),
            timeoutSeconds: 45
        )

        if result.timedOut {
            return RemoteVPNRestartResult(ok: false, snapshot: nil, error: L10n.text("SSH 重启超时（45s）", "SSH restart timed out (45s)"))
        }

        let stdout = String(data: result.stdout, encoding: .utf8) ?? ""
        for rawLine in stdout.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("VPNRESTART=") {
                let jsonStr = String(line.dropFirst(11))
                if let data = jsonStr.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                {
                    if (obj["ok"] as? Bool) == true, let vpnObj = obj["vpn"] as? [String: Any] {
                        return RemoteVPNRestartResult(
                            ok: true,
                            snapshot: parseRemoteVPN(vpnObj),
                            error: nil
                        )
                    }
                    let errMsg = (obj["error"] as? String) ?? L10n.text("远程 VPN 重启失败", "Remote VPN restart failed")
                    return RemoteVPNRestartResult(ok: false, snapshot: nil, error: errMsg)
                }
            }
        }

        let stderr = String(data: result.stderr, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firstLine = stderr.components(separatedBy: .newlines).first ?? ""
        let msg = firstLine.isEmpty
            ? L10n.text("远程重启失败 (exit \(result.exitCode))", "Remote restart failed (exit \(result.exitCode))")
            : String(firstLine.prefix(120))
        return RemoteVPNRestartResult(ok: false, snapshot: nil, error: msg)
    }

    private static func offlineSnapshot(serverId: String, now: Date, error: String) -> ServerStatusSnapshot {
        ServerStatusSnapshot(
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
            updatedAt: now,
            error: error.isEmpty ? L10n.text("离线", "Offline") : String(error.prefix(120))
        )
    }

    private static func sanitizeSingleQuotedArg(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    private static func parseRemoteVPN(_ obj: [String: Any]) -> RemoteVPNStatusSnapshot {
        let latency = (obj["latency_ms"] as? NSNumber)?.intValue
        return RemoteVPNStatusSnapshot(
            isActive: (obj["active"] as? Bool) ?? false,
            region: obj["region"] as? String,
            selectedNode: obj["node"] as? String,
            latencyMs: latency,
            isHealthy: (obj["health"] as? Bool) ?? false,
            autoEnabled: (obj["auto"] as? Bool) ?? false,
            manualStop: (obj["manual_stop"] as? Bool) ?? false,
            paused: (obj["paused"] as? Bool) ?? false,
            note: obj["note"] as? String
        )
    }
}
