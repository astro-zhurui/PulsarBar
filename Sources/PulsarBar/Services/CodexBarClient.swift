// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

enum SubprocessHelper {
    struct Output: Sendable {
        let exitCode: Int32
        let stdout: Data
        let stderr: Data
        let timedOut: Bool
    }

    static func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30
    ) async -> Output {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                if let environment {
                    process.environment = environment
                }
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice

                let outBuffer = LockedData()
                let errBuffer = LockedData()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                    outBuffer.set(data)
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                    errBuffer.set(data)
                    group.leave()
                }

                let finishedSemaphore = DispatchSemaphore(value: 0)
                process.terminationHandler = { _ in
                    finishedSemaphore.signal()
                }

                do {
                    try process.run()
                } catch {
                    let msg = Data(error.localizedDescription.utf8)
                    continuation.resume(returning: Output(exitCode: -1, stdout: Data(), stderr: msg, timedOut: false))
                    return
                }

                let waitResult = finishedSemaphore.wait(timeout: .now() + timeoutSeconds)
                var timedOut = false
                if waitResult == .timedOut {
                    timedOut = true
                    process.terminate()
                    if finishedSemaphore.wait(timeout: .now() + 1.5) == .timedOut {
                        kill(process.processIdentifier, SIGKILL)
                        _ = finishedSemaphore.wait(timeout: .now() + 0.5)
                    }
                }

                _ = group.wait(timeout: .now() + 2.0)
                continuation.resume(
                    returning: Output(
                        exitCode: timedOut ? -2 : process.terminationStatus,
                        stdout: outBuffer.get(),
                        stderr: errBuffer.get(),
                        timedOut: timedOut
                    )
                )
            }
        }
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func set(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

enum CodexBarClient {
    static func resolveCLIURL() -> URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/CodexBarCLI")
        if fm.isExecutableFile(atPath: bundled.path) {
            return bundled
        }

        let cwdVendored = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/CodexBarEngine/CodexBarCLI")
        if fm.isExecutableFile(atPath: cwdVendored.path) {
            return cwdVendored
        }

        let homebrew = URL(fileURLWithPath: "/opt/homebrew/bin/codexbar")
        if fm.isExecutableFile(atPath: homebrew.path) {
            return homebrew
        }
        return nil
    }

    static func extraSearchPaths() -> [String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var paths = [
            "\(home)/.local/bin",
            "\(home)/.gemini/antigravity/bin",
            "\(home)/Library/Application Support/Antigravity/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
        ]

        let optionalToolBins = [
            "\(home)/.volta/bin",
            "\(home)/.bun/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.pnpm",
            "\(home)/Library/pnpm",
            "\(home)/.mise/shims",
            "\(home)/.asdf/shims",
        ]
        for dir in optionalToolBins where fm.fileExists(atPath: dir) {
            paths.append(dir)
        }

        if let nvmBin = newestVersionBin(in: "\(home)/.nvm/versions/node", suffix: "bin") {
            paths.append(nvmBin)
        }
        for fnmRoot in [
            "\(home)/Library/Application Support/fnm/node-versions",
            "\(home)/.local/share/fnm/node-versions",
        ] {
            if let fnmBin = newestVersionBin(in: fnmRoot, suffix: "installation/bin") {
                paths.append(fnmBin)
                break
            }
        }

        paths += [
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        return paths
    }

    private static func newestVersionBin(in root: String, suffix: String) -> String? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: root), !entries.isEmpty else {
            return nil
        }
        let sorted = entries.sorted { a, b in
            a.compare(b, options: .numeric) == .orderedDescending
        }
        for entry in sorted {
            let candidate = "\(root)/\(entry)/\(suffix)"
            if fm.fileExists(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static func buildSubprocessEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["HOME"] = home
        let extraPaths = extraSearchPaths()
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var merged: [String] = []
        for p in extraPaths + existing where !p.isEmpty && !merged.contains(p) {
            merged.append(p)
        }
        env["PATH"] = merged.joined(separator: ":")
        return env
    }

    static func isTransientNetworkError(_ message: String?) -> Bool {
        guard let message, !message.isEmpty else { return false }
        let lower = message.lowercased()
        let transientTokens = [
            "timed out",
            "timeout",
            "network error",
            "connection was lost",
            "could not connect",
            "cannot connect",
            "not connected to the internet",
            "offline",
            "cannot find host",
            "dns",
            "connection reset",
            "broken pipe",
            "unexpected eof",
            "eof",
            "temporarily unavailable",
            "502",
            "503",
            "504",
            "查询超时",
            "query timed out",
        ]
        return transientTokens.contains { lower.contains($0) }
    }

    static func fetch(provider: ProviderItemConfig) async -> ProviderUsageSnapshot {
        let first = await fetchOnce(provider: provider)
        let isOuterTimeout = (first.error?.contains("查询超时") ?? false)
            || (first.error?.lowercased().contains("query timed out") ?? false)
        guard !first.hasData,
              isTransientNetworkError(first.error),
              !isOuterTimeout
        else {
            return first
        }
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        if Task.isCancelled { return first }
        let retry = await fetchOnce(provider: provider)
        return retry.hasData ? retry : first
    }

    private static func fetchOnce(provider: ProviderItemConfig) async -> ProviderUsageSnapshot {
        let now = Date()
        guard let cliURL = resolveCLIURL() else {
            return errorSnapshot(
                providerId: provider.id,
                message: L10n.text("未找到内置 CodexBarCLI 引擎", "Bundled CodexBarCLI engine not found"),
                now: now
            )
        }

        var args = ["usage", "--provider", provider.id, "--json"]
        if let source = provider.source, !source.isEmpty {
            args += ["--source", source]
        }

        let result = await SubprocessHelper.run(
            executableURL: cliURL,
            arguments: args,
            environment: buildSubprocessEnvironment(),
            timeoutSeconds: 35
        )

        if result.timedOut {
            return errorSnapshot(providerId: provider.id, message: L10n.text("查询超时（35s）", "Query timed out (35s)"), now: now)
        }

        guard let jsonData = extractJSONPayload(from: result.stdout) else {
            let errText = String(data: result.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let msg = errText.isEmpty
                ? L10n.text("返回数据无效 (exit \(result.exitCode))", "Invalid output (exit \(result.exitCode))")
                : String(errText.prefix(160))
            return errorSnapshot(providerId: provider.id, message: msg, now: now)
        }

        do {
            let decoded = try JSONDecoder().decode([CLIUsageEntry].self, from: jsonData)
            guard let entry = decoded.first(where: { $0.provider.lowercased() == provider.id.lowercased() }) ?? decoded.first else {
                return errorSnapshot(
                    providerId: provider.id,
                    message: L10n.text("未返回 \(provider.id) 数据", "No usage data returned for \(provider.id)"),
                    now: now
                )
            }
            if let errObj = entry.error, let msg = errObj.message, !msg.isEmpty {
                return errorSnapshot(providerId: provider.id, message: msg, now: now)
            }
            return mapEntry(entry, providerId: provider.id, now: now)
        } catch {
            return errorSnapshot(
                providerId: provider.id,
                message: L10n.text("JSON 解析失败：\(error.localizedDescription)", "JSON parse error: \(error.localizedDescription)"),
                now: now
            )
        }
    }

    private static func extractJSONPayload(from data: Data) -> Data? {
        guard let str = String(data: data, encoding: .utf8) else { return nil }
        guard let start = str.firstIndex(of: "["), let end = str.lastIndex(of: "]"), start <= end else {
            return nil
        }
        return String(str[start...end]).data(using: .utf8)
    }

    private static func mapEntry(_ entry: CLIUsageEntry, providerId: String, now: Date) -> ProviderUsageSnapshot {
        let u = entry.usage
        let primaryLabel = entry.rateWindowLabels?.primary ?? "Session"
        let secondaryLabel = entry.rateWindowLabels?.secondary ?? "Weekly"
        let updatedAt = parseISO8601(u?.updatedAt) ?? now
        let plan = u?.loginMethod ?? u?.identity?.loginMethod ?? u?.planObservation?.rawPlan

        let extras: [NamedWindowSnapshot] = (u?.extraRateWindows ?? []).map { raw in
            NamedWindowSnapshot(
                id: raw.id,
                title: raw.title,
                window: mapWindow(raw.window)
            )
        }

        return ProviderUsageSnapshot(
            providerId: providerId,
            source: entry.source,
            plan: plan,
            primaryLabel: primaryLabel,
            secondaryLabel: secondaryLabel,
            primary: u?.primary.map(mapWindow),
            secondary: u?.secondary.map(mapWindow),
            tertiary: u?.tertiary.map(mapWindow),
            extraWindows: extras,
            updatedAt: updatedAt,
            error: nil
        )
    }

    private static func mapWindow(_ w: CLIRateWindow) -> RateWindowSnapshot {
        RateWindowSnapshot(
            usedPercent: w.usedPercent,
            windowMinutes: w.windowMinutes,
            resetsAt: parseISO8601(w.resetsAt),
            resetDescription: w.resetDescription
        )
    }

    private static func parseISO8601(_ str: String?) -> Date? {
        guard let str, !str.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: str) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: str)
    }

    private static func errorSnapshot(providerId: String, message: String, now: Date) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            providerId: providerId,
            source: nil,
            plan: nil,
            primaryLabel: "Session",
            secondaryLabel: "Weekly",
            primary: nil,
            secondary: nil,
            tertiary: nil,
            extraWindows: [],
            updatedAt: now,
            error: message
        )
    }
}

// MARK: - CodexBarCLI JSON Decodable Models

private struct CLIUsageEntry: Decodable {
    let provider: String
    let source: String?
    let usage: CLIUsagePayload?
    let rateWindowLabels: CLIRateWindowLabels?
    let error: CLIErrorPayload?
}

private struct CLIErrorPayload: Decodable {
    let message: String?
}

private struct CLIRateWindowLabels: Decodable {
    let primary: String?
    let secondary: String?
}

private struct CLIUsagePayload: Decodable {
    let primary: CLIRateWindow?
    let secondary: CLIRateWindow?
    let tertiary: CLIRateWindow?
    let extraRateWindows: [CLINamedRateWindow]?
    let updatedAt: String?
    let loginMethod: String?
    let identity: CLIIdentity?
    let planObservation: CLIPlanObservation?
}

private struct CLIIdentity: Decodable {
    let loginMethod: String?
}

private struct CLIPlanObservation: Decodable {
    let rawPlan: String?
}

private struct CLINamedRateWindow: Decodable {
    let id: String
    let title: String
    let window: CLIRateWindow
}

private struct CLIRateWindow: Decodable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt: String?
    let resetDescription: String?
}
