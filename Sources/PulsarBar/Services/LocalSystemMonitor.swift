// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Darwin
import Foundation
import IOKit

/// Zero-subprocess, unprivileged native macOS telemetry collector.
/// Reads CPU ticks, Activity Monitor-aligned memory/swap/pressure, 64-bit physical NIC throughput
/// (excluding utun/lo to avoid double-counting Mihomo VPN traffic), IOKit block storage read/write
/// throughput, and APFS disk capacity.
final class LocalSystemMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let chipName: String
    private let cores: Int
    private let totalMemoryBytes: UInt64
    private let pageSize: UInt64

    private struct CPUTicks {
        let user: UInt32
        let sys: UInt32
        let idle: UInt32
        let nice: UInt32
    }

    private var prevCPUTicks: CPUTicks?
    private var prevSampleUptime: TimeInterval?
    private var prevNetTotals: (ibytes: UInt64, obytes: UInt64)?
    private var prevInterfaceBytes: [String: (ibytes: UInt64, obytes: UInt64)] = [:]
    private var lastActiveInterface: String = "en0"
    private var prevDiskTotals: (readBytes: UInt64, writeBytes: UInt64)?

    private var lastDiskSpaceCheck: TimeInterval = 0
    private var cachedDiskPath: String = "/"
    private var cachedDiskSpace: (usedPercent: Int?, availText: String?) = (nil, nil)

    private let maxHistoryPoints = 30
    private var netDownHistory: [Double] = []
    private var netUpHistory: [Double] = []
    private var diskReadHistory: [Double] = []
    private var diskWriteHistory: [Double] = []

    init() {
        self.chipName = Self.readChipShortName()
        self.cores = ProcessInfo.processInfo.processorCount
        self.totalMemoryBytes = ProcessInfo.processInfo.physicalMemory

        var ps: vm_size_t = 0
        if host_page_size(mach_host_self(), &ps) == KERN_SUCCESS, ps > 0 {
            self.pageSize = UInt64(ps)
        } else {
            self.pageSize = 16_384
        }

        // Prime baseline counters immediately so the very first UI sample has a valid delta.
        let nowMono = ProcessInfo.processInfo.systemUptime
        self.prevSampleUptime = nowMono
        self.prevCPUTicks = Self.readCPUTicks()
        if let net = Self.readPhysicalNetworkBytes() {
            self.prevNetTotals = (net.totalIn, net.totalOut)
            self.prevInterfaceBytes = net.perInterface
            if let first = net.primaryName {
                self.lastActiveInterface = first
            }
        }
        self.prevDiskTotals = Self.readDiskIOBytes()
    }

    func sample(diskPath: String = "/") -> LocalSystemSnapshot {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        let nowMono = ProcessInfo.processInfo.systemUptime
        let rawDt = prevSampleUptime.map { nowMono - $0 } ?? 0
        let dt = rawDt >= 0.15 ? rawDt : 0
        prevSampleUptime = nowMono

        // 1. CPU ticks delta
        var cpuUserPct = 0.0
        var cpuSysPct = 0.0
        if let curTicks = Self.readCPUTicks() {
            if let prev = prevCPUTicks {
                let dUser = UInt64(curTicks.user &- prev.user) + UInt64(curTicks.nice &- prev.nice)
                let dSys = UInt64(curTicks.sys &- prev.sys)
                let dIdle = UInt64(curTicks.idle &- prev.idle)
                let dTotal = dUser + dSys + dIdle
                if dTotal > 0 {
                    cpuUserPct = min(100.0, max(0.0, Double(dUser) / Double(dTotal) * 100.0))
                    cpuSysPct = min(100.0, max(0.0, Double(dSys) / Double(dTotal) * 100.0))
                }
            }
            prevCPUTicks = curTicks
        }

        // 2. Load average
        var loads: [Double] = [0, 0, 0]
        let hasLoad = getloadavg(&loads, 3) >= 3

        // 3. Memory + Swap + Pressure
        let mem = Self.readMemoryStats(pageSize: pageSize, totalBytes: totalMemoryBytes)
        let swap = Self.readSwapUsage()
        let pressure = Self.readMemoryPressure()

        // 4. Physical Network throughput (en* / pdp_ip*, excluding lo0 / utun* to avoid VPN double-counting)
        var netDownBps = 0.0
        var netUpBps = 0.0
        if let net = Self.readPhysicalNetworkBytes() {
            if dt > 0, let prev = prevNetTotals {
                let dIn = net.totalIn >= prev.ibytes ? (net.totalIn - prev.ibytes) : 0
                let dOut = net.totalOut >= prev.obytes ? (net.totalOut - prev.obytes) : 0
                netDownBps = Double(dIn) / dt
                netUpBps = Double(dOut) / dt
            }
            // Pick the physical interface with highest traffic delta for display badge
            var bestIf: String?
            var bestDelta: UInt64 = 0
            for (name, cur) in net.perInterface {
                if let old = prevInterfaceBytes[name] {
                    let delta = (cur.ibytes >= old.ibytes ? cur.ibytes - old.ibytes : 0)
                        + (cur.obytes >= old.obytes ? cur.obytes - old.obytes : 0)
                    if delta > bestDelta {
                        bestDelta = delta
                        bestIf = name
                    }
                }
            }
            if let bestIf {
                lastActiveInterface = bestIf
            } else if let primary = net.primaryName, !net.perInterface.keys.contains(lastActiveInterface) {
                lastActiveInterface = primary
            }
            prevNetTotals = (net.totalIn, net.totalOut)
            prevInterfaceBytes = net.perInterface
        }

        // 5. Disk I/O throughput via IOKit IOBlockStorageDriver
        var diskReadBps = 0.0
        var diskWriteBps = 0.0
        if let diskIO = Self.readDiskIOBytes() {
            if dt > 0, let prev = prevDiskTotals {
                let dRead = diskIO.readBytes >= prev.readBytes ? (diskIO.readBytes - prev.readBytes) : 0
                let dWrite = diskIO.writeBytes >= prev.writeBytes ? (diskIO.writeBytes - prev.writeBytes) : 0
                diskReadBps = Double(dRead) / dt
                diskWriteBps = Double(dWrite) / dt
            }
            prevDiskTotals = diskIO
        }

        // 6. APFS Disk space (refresh every 10s or when path changes)
        let normalizedPath = diskPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "/" : diskPath
        if normalizedPath != cachedDiskPath || lastDiskSpaceCheck == 0 || (nowMono - lastDiskSpaceCheck) >= 10.0 {
            cachedDiskPath = normalizedPath
            cachedDiskSpace = Self.readDiskSpace(path: normalizedPath)
            lastDiskSpaceCheck = nowMono
        }

        // 7. Append to 30-point ring buffers (only when we had a real dt so initial zero doesn't skew graphs)
        if dt > 0 || netDownHistory.isEmpty {
            appendHistory(&netDownHistory, value: netDownBps)
            appendHistory(&netUpHistory, value: netUpBps)
            appendHistory(&diskReadHistory, value: diskReadBps)
            appendHistory(&diskWriteHistory, value: diskWriteBps)
        }

        return LocalSystemSnapshot(
            chipName: chipName,
            cores: cores,
            cpuUserPercent: cpuUserPct,
            cpuSysPercent: cpuSysPct,
            load1: hasLoad ? loads[0] : nil,
            load5: hasLoad ? loads[1] : nil,
            load15: hasLoad ? loads[2] : nil,
            memUsedBytes: mem.usedBytes,
            memTotalBytes: totalMemoryBytes,
            memAppBytes: mem.appBytes,
            memWiredBytes: mem.wiredBytes,
            memCompressedBytes: mem.compressedBytes,
            swapUsedBytes: swap.usedBytes,
            swapTotalBytes: swap.totalBytes,
            memoryPressure: pressure,
            netInterfaceName: lastActiveInterface,
            netDownBytesPerSec: netDownBps,
            netUpBytesPerSec: netUpBps,
            diskReadBytesPerSec: diskReadBps,
            diskWriteBytesPerSec: diskWriteBps,
            diskUsedPercent: cachedDiskSpace.usedPercent,
            diskAvail: cachedDiskSpace.availText,
            netDownHistory: netDownHistory,
            netUpHistory: netUpHistory,
            diskReadHistory: diskReadHistory,
            diskWriteHistory: diskWriteHistory,
            updatedAt: now
        )
    }

    private func appendHistory(_ array: inout [Double], value: Double) {
        array.append(max(0, value))
        if array.count > maxHistoryPoints {
            array.removeFirst(array.count - maxHistoryPoints)
        }
    }

    // MARK: - Low-level Darwin / IOKit Readers

    private static func readChipShortName() -> String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return "Mac"
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else {
            return "Mac"
        }
        let raw = buffer.withUnsafeBufferPointer { ptr -> String in
            guard let base = ptr.baseAddress else { return "" }
            return String(cString: base)
        }.trimmingCharacters(in: .whitespacesAndNewlines)

        if raw.hasPrefix("Apple ") {
            return String(raw.dropFirst("Apple ".count))
        }
        if raw.contains("Intel") {
            if let idx = raw.range(of: "Core(TM) ") {
                let tail = String(raw[idx.upperBound...])
                return tail.components(separatedBy: " ").first ?? "Intel"
            }
            return "Intel"
        }
        return raw.isEmpty ? "Mac" : String(raw.prefix(16))
    }

    private static func readCPUTicks() -> CPUTicks? {
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var info = host_cpu_load_info_data_t()
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return CPUTicks(
            user: info.cpu_ticks.0,
            sys: info.cpu_ticks.1,
            idle: info.cpu_ticks.2,
            nice: info.cpu_ticks.3
        )
    }

    private struct MemoryReading {
        let usedBytes: UInt64
        let appBytes: UInt64
        let wiredBytes: UInt64
        let compressedBytes: UInt64
    }

    private static func readMemoryStats(pageSize: UInt64, totalBytes: UInt64) -> MemoryReading {
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var info = vm_statistics64_data_t()
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            return MemoryReading(usedBytes: 0, appBytes: 0, wiredBytes: 0, compressedBytes: 0)
        }

        // Matches Activity Monitor "Memory Used": (internal - purgeable) + wired + compressed
        let internalPages = UInt64(info.internal_page_count)
        let purgeablePages = UInt64(info.purgeable_count)
        let appPages = internalPages >= purgeablePages ? (internalPages - purgeablePages) : 0
        let wiredPages = UInt64(info.wire_count)
        let compressedPages = UInt64(info.compressor_page_count)

        let appBytes = appPages * pageSize
        let wiredBytes = wiredPages * pageSize
        let compressedBytes = compressedPages * pageSize
        let usedBytes = min(totalBytes, appBytes + wiredBytes + compressedBytes)

        return MemoryReading(
            usedBytes: usedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes
        )
    }

    private static func readSwapUsage() -> (usedBytes: UInt64, totalBytes: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (swap.xsu_used, swap.xsu_total)
    }

    private static func readMemoryPressure() -> MemoryPressureLevel {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .normal
        }
        switch level {
        case 4: return .critical
        case 2: return .warning
        default: return .normal
        }
    }

    private struct NetworkBytesReading {
        let totalIn: UInt64
        let totalOut: UInt64
        let perInterface: [String: (ibytes: UInt64, obytes: UInt64)]
        let primaryName: String?
    }

    /// Uses NET_RT_IFLIST2 (if_msghdr2 / if_data64) for wrap-free 64-bit byte counters on physical NICs.
    private static func readPhysicalNetworkBytes() -> NetworkBytesReading? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else {
            return nil
        }

        var buffer = [UInt8](repeating: 0, count: len + 4096)
        var actualLen = buffer.count
        guard sysctl(&mib, UInt32(mib.count), &buffer, &actualLen, nil, 0) == 0, actualLen > 0 else {
            return nil
        }

        let hdrSize = MemoryLayout<if_msghdr>.size
        let hdr2Size = MemoryLayout<if_msghdr2>.size
        let sdlDataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) ?? 8

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var perIf: [String: (ibytes: UInt64, obytes: UInt64)] = [:]
        var primaryName: String?

        buffer.withUnsafeBytes { rawBuf in
            var offset = 0
            while offset + hdrSize <= actualLen {
                let hdr = rawBuf.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= actualLen else { break }

                if Int32(hdr.ifm_type) == RTM_IFINFO2, msgLen >= hdr2Size {
                    let msg2 = rawBuf.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let flags = msg2.ifm_flags
                    let isUp = (flags & IFF_UP) != 0
                    let isRunning = (flags & IFF_RUNNING) != 0
                    let isLoopback = (flags & IFF_LOOPBACK) != 0

                    if isUp && isRunning && !isLoopback {
                        let sdlOffset = offset + hdr2Size
                        if sdlOffset + MemoryLayout<sockaddr_dl>.size <= offset + msgLen {
                            let sdl = rawBuf.loadUnaligned(fromByteOffset: sdlOffset, as: sockaddr_dl.self)
                            let nameLen = Int(sdl.sdl_nlen)
                            let nameStart = sdlOffset + sdlDataOffset
                            if nameLen > 0, nameStart + nameLen <= offset + msgLen {
                                let nameBytes = rawBuf[nameStart..<(nameStart + nameLen)]
                                if let name = String(bytes: nameBytes, encoding: .utf8),
                                   Self.isPhysicalNetworkInterface(name)
                                {
                                    let ibytes = msg2.ifm_data.ifi_ibytes
                                    let obytes = msg2.ifm_data.ifi_obytes
                                    totalIn &+= ibytes
                                    totalOut &+= obytes
                                    perIf[name] = (ibytes, obytes)
                                    if primaryName == nil || name == "en0" {
                                        primaryName = name
                                    }
                                }
                            }
                        }
                    }
                }
                offset += msgLen
            }
        }

        return NetworkBytesReading(
            totalIn: totalIn,
            totalOut: totalOut,
            perInterface: perIf,
            primaryName: primaryName
        )
    }

    private static func isPhysicalNetworkInterface(_ name: String) -> Bool {
        // Count hardware Ethernet/Wi-Fi (en*) and cellular/tethered (pdp_ip*) interfaces only.
        // Excludes lo*, utun*, awdl*, llw*, bridge*, anpi*, ap*, vmnet* to prevent VPN double-counting.
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    private static func readDiskIOBytes() -> (readBytes: UInt64, writeBytes: UInt64)? {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return nil
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var foundAny = false

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer { IOObjectRelease(entry) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = propsRef?.takeRetainedValue() as? [String: Any],
               let stats = dict["Statistics"] as? [String: Any]
            {
                let r = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                let w = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
                totalRead &+= r
                totalWrite &+= w
                foundAny = true
            }
            entry = IOIteratorNext(iterator)
        }

        return foundAny ? (totalRead, totalWrite) : nil
    }

    private static func readDiskSpace(path: String) -> (usedPercent: Int?, availText: String?) {
        let url = URL(fileURLWithPath: path)
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
            ])
            guard let totalInt = values.volumeTotalCapacity, totalInt > 0 else {
                return (nil, nil)
            }
            let total = Double(totalInt)
            let avail: Double
            if let imp = values.volumeAvailableCapacityForImportantUsage, imp >= 0 {
                avail = Double(imp)
            } else if let plain = values.volumeAvailableCapacity, plain >= 0 {
                avail = Double(plain)
            } else {
                return (nil, nil)
            }
            let used = max(0, total - avail)
            let pct = Int((used / total * 100.0).rounded())
            return (min(100, max(0, pct)), Self.formatCapacity(avail))
        } catch {
            return (nil, nil)
        }
    }

    private static func formatCapacity(_ bytes: Double) -> String {
        let tb = 1_000_000_000_000.0
        let gb = 1_000_000_000.0
        let mb = 1_000_000.0
        if bytes >= tb {
            return String(format: "%.1fT", bytes / tb)
        }
        if bytes >= gb {
            let val = bytes / gb
            return val >= 100 ? String(format: "%.0fG", val) : String(format: "%.0fG", val)
        }
        return String(format: "%.0fM", bytes / mb)
    }
}
