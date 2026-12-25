import Darwin
import Foundation

// One TASK_VM_INFO observation, not a maximum of polling samples. The kernel
// lifetime peak can retain a short burst between the monitor's five-second
// polls. Returned counts gate each revision's fields; unknown is never zero.
// This is diagnostic metadata, not a memory admission or jetsam policy.
struct ExtensionMemoryFootprint {
    enum ReadStatus: String {
        case complete
        case partial
        case taskInfoFailed = "task_info_failed"
        case invalidCount = "invalid_count"
        case shortCurrent = "short_current"
        case invalidCurrent = "invalid_current"
    }

    let status: ReadStatus
    let currentByteCount: Int64?
    let kernelPeakByteCount: Int64?
    // Advisory available-memory result. A reported zero stays distinct from
    // an unreported field, but can also mean no applicable app limit. Neither
    // zero nor a positive value establishes a fixed process limit.
    let limitRemainingByteCount: Int64?

    static let capacity = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride
    )
    static let currentMinimumCount = countThrough(\.phys_footprint)
    static let peakMinimumCount = countThrough(\.ledger_phys_footprint_peak)
    static let remainingMinimumCount = countThrough(\.limit_bytes_remaining)

    private static func countThrough<Value>(
        _ field: KeyPath<task_vm_info_data_t, Value>
    ) -> mach_msg_type_number_t {
        guard let offset = MemoryLayout<task_vm_info_data_t>.offset(of: field) else {
            return .max
        }
        let wordSize = MemoryLayout<natural_t>.stride
        return mach_msg_type_number_t((offset + MemoryLayout<Value>.size + wordSize - 1) / wordSize)
    }

    static func decode(
        result: kern_return_t,
        count: mach_msg_type_number_t,
        info: task_vm_info_data_t
    ) -> Self {
        func unavailable(_ status: ReadStatus) -> Self {
            Self(status: status, currentByteCount: nil, kernelPeakByteCount: nil, limitRemainingByteCount: nil)
        }
        guard result == KERN_SUCCESS else { return unavailable(.taskInfoFailed) }
        guard count <= capacity else { return unavailable(.invalidCount) }
        guard count >= currentMinimumCount else { return unavailable(.shortCurrent) }
        guard let current = Int64(exactly: info.phys_footprint), current > 0 else {
            return unavailable(.invalidCurrent)
        }
        let peak: Int64? = count >= peakMinimumCount && info.ledger_phys_footprint_peak >= current
            ? info.ledger_phys_footprint_peak : nil
        let remaining = count >= remainingMinimumCount
            ? Int64(exactly: info.limit_bytes_remaining) : nil
        return Self(
            status: peak != nil && remaining != nil ? .complete : .partial,
            currentByteCount: current,
            kernelPeakByteCount: peak,
            limitRemainingByteCount: remaining
        )
    }

    static func capture(
        read: (inout task_vm_info_data_t, inout mach_msg_type_number_t) -> kern_return_t = readTaskInfo
    ) -> Self {
        var info = task_vm_info_data_t()
        var count = capacity
        let result = read(&info, &count)
        return decode(result: result, count: count, info: info)
    }

    private static func readTaskInfo(
        _ info: inout task_vm_info_data_t,
        _ count: inout mach_msg_type_number_t
    ) -> kern_return_t {
        let capacity = Int(count)
        return withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
    }

    // The existing SDK log/pressure recorder still receives the current
    // footprint, never the historical peak. On a failed read, do not overwrite
    // its last observation with a made-up zero; the OSLog row is explicitly
    // unavailable and has no numeric current/Go snapshot that could qualify.
    func logLine(event: String, recordSDK: (String, Int64) -> String) -> String {
        let prefix = currentByteCount.map { recordSDK(event, $0) } ?? "[memory] event=\(event)"
        func value(_ byteCount: Int64?) -> String { byteCount.map(String.init) ?? "unavailable" }
        return prefix + " phys_snapshot_status=\(status.rawValue)" +
            " phys_current_available=\(currentByteCount != nil)" +
            " phys_kernel_peak_available=\(kernelPeakByteCount != nil)" +
            " phys_kernel_peak_bytes=\(value(kernelPeakByteCount))" +
            " phys_limit_remaining_available=\(limitRemainingByteCount != nil)" +
            " phys_limit_remaining_bytes=\(value(limitRemainingByteCount))"
    }
}

// The per-device memory target PacketTunnelProvider passes to
// SdkNewDeviceLocalWithMemoryTarget, and the process budget it passes to
// SdkSetMemoryLimit. The two are one decision: connect draws the H3 carrier
// windows from the device target (the stream window is three quarters of the
// carrier's eighth, so 3 * target / 32), while the device target itself has to
// be backed by the process budget.
//
// Two constraints bind the pair, and macOS satisfies both:
//
//   backing    the device targets plus the message pools must fit the process
//              budget. The pools retain at most a sixteenth of it (24 MiB of
//              384), but the check keeps the 14 of 34 parts it reserved when
//              they took that much, so a target may be at most 20/34 of the
//              budget. 128 MiB <= 20/34 * 384 MiB = 225.9.
//   collector  SdkSetMemoryLimit is also the go soft limit, and live heap
//              amplifies about threefold at the runtime; a target too close to
//              its soft limit reproduces the measured mobile collection storm.
//              The budget is therefore at least three times the target:
//              384 MiB = 3 * 128 MiB.
//
// iOS uses a 32-MiB admission target inside the same 32-MiB Go soft limit
// (owner, 2026-12-17: back to 32/32 from the 28/32 of 2026-12-15, "With the
// other fixes I think 32/32 might be stable now"). The sdk's iOS memory policy
// keeps its 14-MiB runtime reserve inside the soft limit, so the device's
// admission ledger holds at most 18 MiB at 32 as it did at 28. The sdk sizes
// the app's provider bound from the same 32 MiB
// (advanced_provider_settings.go), so the two move together. Its message pools'
// free lists retain at most a sixteenth of the 32-MiB limit, 2 MiB (0.75 MiB
// before), the rule SdkSetMemoryLimit applies on every platform (sdk
// setMessagePoolsForMemoryLimit), and overlapping admission children spend a
// shared root. These values do not establish total footprint:
// a signed physical-device run must keep the extension's kernel lifetime peak
// strictly below 50 MiB. macOS reports no packet-tunnel jetsam limit
// (and no job object or rlimit stands in for one), so it runs the desktop
// tiers.
//
// macOS has two of them. The base pair is the floor; a Mac measuring more than
// largeHostThresholdByteCount of physical memory gets the large pair, which
// doubles both numbers and so doubles the H3 stream window again. The tier is
// chosen from MEASURED host memory (hw.memsize), never from an assumption, and
// a Mac whose memory cannot be read takes the base pair: an unknown host is not
// a large host.
enum TunnelDeviceMemoryTarget {
    static let iosByteCount: Int64 = 32 * 1024 * 1024
    static let macosByteCount: Int64 = 128 * 1024 * 1024
    static let macosLargeHostByteCount: Int64 = 256 * 1024 * 1024

    static let iosProcessBudgetByteCount: Int64 = 32 * 1024 * 1024
    static let macosProcessBudgetByteCount: Int64 = 384 * 1024 * 1024
    static let macosLargeHostProcessBudgetByteCount: Int64 = 768 * 1024 * 1024

    // THE BAR: every machine sold as 8 GiB or more takes the large tier. The
    // same bar on macOS, Windows and the Linux daemon.
    //
    // This is a product decision rather than a memory one: the throughput the
    // larger window buys is the product, and it is wanted on ordinary machines
    // rather than on workstations alone. It is a deliberate trade, and worth
    // stating as one. The 256 MiB target permits a 768 MiB process budget, and
    // that budget is the go soft limit -- not a ceiling the process avoids, but
    // the level the collector lets live heap climb toward before it works hard.
    // On a machine just over this bar, a steady-state extension approaching
    // that figure is a real share of the machine. The program spends that
    // memory because the throughput is what it is buying.
    //
    // Two things a later reader will need if the bar is ever revisited. Host
    // memory is a weak proxy for a link fast enough to make the receive window
    // bind, so some hosts over the bar -- laptops on wireless, mostly -- pay
    // the memory and never reach the throughput it buys. And the instrument
    // that would size this on the thing that actually predicts the need is an
    // explicit opt-in, or promotion on measured throughput, rather than any RAM
    // threshold; either is a different change from this one.
    //
    // WHY THE NUMBER BELOW IS 7 AND NOT 8 -- do not round it up. A probe
    // reports usable memory, and usable memory is below the size a machine is
    // sold as: on Linux and Windows, firmware, the kernel and an integrated
    // GPU's carve-out come off before /proc/meminfo or GlobalMemoryStatusEx
    // report anything, so a machine sold as 8 GiB reads roughly 7.6-7.8 GiB. A
    // bar set at the nominal 8 GiB would exclude exactly the machines it exists
    // to include, and would silently send every base-model 8 GiB machine back
    // to the small tier. The threshold sits a whole GiB below nominal so that
    // cannot happen, while anything genuinely smaller -- a 6 GiB machine reads
    // about 5.7 -- stays base. hw.memsize reports installed memory exactly
    // (8,589,934,592 on an 8 GiB Mac), which clears the bar just as well, and
    // the bar is kept identical across platforms rather than tuned per probe.
    //
    // The comparison is strict -- measured memory must EXCEED 7 GiB -- which
    // sits naturally with a threshold chosen below the nominal size. The tests
    // pin the boundary and the machines the decision is about: an exact 8 GiB
    // reading and a realistic 7.68 GiB one must both be large, so rounding this
    // up fails them.
    static let largeHostThresholdByteCount: Int64 = 7 * 1024 * 1024 * 1024

    // The backing check reserves 14 of 34 parts of the process budget for the
    // message pools, leaving 20 parts for the device targets it backs. The sdk
    // now sizes the pools to at most a sixteenth of the budget on every
    // platform (sdk setMessagePoolsForMemoryLimit), so the reservation is the
    // earlier, larger one, and every tier it passes stays backed.
    static let poolRatioParts: Int64 = 14
    static let budgetRatioParts: Int64 = 34

    // The go soft limit is the process budget, and live heap amplifies about
    // threefold; treat three as a floor rather than an estimate.
    static let collectorBudgetMultiple: Int64 = 3

    // One tier: a device target and the process budget that backs it, which are
    // only ever chosen together.
    struct Tier: Equatable {
        let deviceTargetByteCount: Int64
        let processBudgetByteCount: Int64

        // backing: the target is at most 20/34 of the budget
        var isBacked: Bool {
            deviceTargetByteCount * budgetRatioParts
                <= processBudgetByteCount * (budgetRatioParts - poolRatioParts)
        }

        // collector: the budget is at least three times the target
        var isCollectorSafe: Bool {
            collectorBudgetMultiple * deviceTargetByteCount <= processBudgetByteCount
        }
    }

    // The macOS tier for a host with `hostMemoryByteCount` bytes of physical
    // memory. nil or a nonpositive measurement takes the base tier, which is
    // now the RARE path -- genuinely small hosts, and hosts whose probe failed
    // -- and so the one to keep pinned by tests rather than by practice.
    static func macosTier(hostMemoryByteCount: Int64?) -> Tier {
        guard let hostMemoryByteCount, largeHostThresholdByteCount < hostMemoryByteCount else {
            return Tier(
                deviceTargetByteCount: macosByteCount,
                processBudgetByteCount: macosProcessBudgetByteCount
            )
        }
        return Tier(
            deviceTargetByteCount: macosLargeHostByteCount,
            processBudgetByteCount: macosLargeHostProcessBudgetByteCount
        )
    }

    static let iosTier = Tier(
        deviceTargetByteCount: iosByteCount,
        processBudgetByteCount: iosProcessBudgetByteCount
    )

    // Physical memory in bytes, or nil when it cannot be read. hw.memsize is
    // the machine's RAM; a packet-tunnel extension is not in a container that
    // could bound it below that.
    static func hostMemoryByteCount() -> Int64? {
        var byteCount: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname("hw.memsize", &byteCount, &size, nil, 0) == 0,
              size == MemoryLayout<UInt64>.size,
              0 < byteCount, byteCount <= UInt64(Int64.max) else {
            return nil
        }
        return Int64(byteCount)
    }

    // Resolved once per process. That is the point rather than an optimisation:
    // the budget is set when the provider is created and the target when the
    // session starts, and the two must come from the SAME tier.
    static let tier: Tier = {
#if os(iOS)
        return iosTier
#else
        return macosTier(hostMemoryByteCount: hostMemoryByteCount())
#endif
    }()

    static var byteCount: Int64 { tier.deviceTargetByteCount }

    static var processBudgetByteCount: Int64 { tier.processBudgetByteCount }
}

// Owns cleanup while PacketTunnelProvider is assembling a session. If setup
// returns early, deinit closes the partially-started SDK device. Once the
// provider has installed its full session close closure, commit transfers that
// responsibility to the provider. Lifecycle and deferred startup callers share
// only the short take/disarm lock; cleanup itself never runs under that lock.
final class TunnelStartupCleanup {
    private let lock = NSLock()
    private var cleanup: (() -> Void)?

    init(_ cleanup: @escaping () -> Void) {
        self.cleanup = cleanup
    }

    func commit() {
        lock.lock()
        let previous = cleanup
        cleanup = nil
        lock.unlock()
        withExtendedLifetime(previous) {}
    }

    func cleanUpNow() {
        lock.lock()
        let cleanup = cleanup
        self.cleanup = nil
        lock.unlock()
        cleanup?()
    }

    deinit {
        cleanUpNow()
    }
}

enum TunnelPacketBatchCodec {
    static let maxPacketCount = 64
    static let maxEncodedByteCount = 96 * 1024

    // Each emitted Data is a complete uint16-length-prefixed frame bounded by
    // both packet count and bytes. Invalid individual packets are skipped, as
    // they were by the prior bridge implementation.
    static func encode(_ packets: [Data], emit: (Data) -> Void) {
        var batch = Data()
        var batchPacketCount = 0

        for packet in packets {
            guard !packet.isEmpty, packet.count <= Int(UInt16.max) else {
                continue
            }

            let encodedByteCount = 2 + packet.count
            if batchPacketCount == maxPacketCount
                || (!batch.isEmpty && maxEncodedByteCount < batch.count + encodedByteCount) {
                emit(batch)
                batch = Data()
                batchPacketCount = 0
            }

            if batch.isEmpty {
                batch.reserveCapacity(min(maxEncodedByteCount, max(2048, encodedByteCount)))
            }
            var packetByteCount = UInt16(packet.count).bigEndian
            Swift.withUnsafeBytes(of: &packetByteCount) {
                batch.append(contentsOf: $0)
            }
            batch.append(packet)
            batchPacketCount += 1
        }

        if !batch.isEmpty {
            emit(batch)
        }
    }

    // Validates the whole frame before copying or emitting any packet, so a
    // corrupt suffix cannot cause a partial write to NEPacketTunnelFlow.
    @discardableResult
    static func decode(
        _ packetBatchBytes: Data,
        emit: (Data, UInt8) -> Void
    ) -> Bool {
        guard !packetBatchBytes.isEmpty,
              packetBatchBytes.count <= maxEncodedByteCount else {
            return false
        }

        return packetBatchBytes.withUnsafeBytes { rawBuffer -> Bool in
            guard let bytes = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return false
            }

            var offset = 0
            var packetCount = 0
            while offset < rawBuffer.count {
                guard packetCount < maxPacketCount,
                      2 <= rawBuffer.count - offset else {
                    return false
                }
                let packetByteCount = (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
                offset += 2
                guard 0 < packetByteCount,
                      packetByteCount <= rawBuffer.count - offset else {
                    return false
                }
                offset += packetByteCount
                packetCount += 1
            }

            offset = 0
            while offset < rawBuffer.count {
                let packetByteCount = (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
                offset += 2
                let ipVersion = bytes[offset] >> 4
                if ipVersion == 4 || ipVersion == 6 {
                    emit(Data(bytes: bytes + offset, count: packetByteCount), ipVersion)
                }
                offset += packetByteCount
            }
            return true
        }
    }
}
