import Darwin
import Foundation
import OSLog
import URnetworkExtensionSdk

/// The extension's TASK_VM_INFO.phys_footprint for the SDK's memory brake
/// (sdk memory_brake.go), which reads it a few times a second on its own
/// goroutine and decides there: one task_info call, no Go statistics and no
/// log line. -1 when the read fails, which the brake skips.
final class ExtensionPhysicalFootprintSource: NSObject, SdkPhysicalFootprintSourceProtocol {
    func physicalFootprintByteCount() -> Int64 {
        ExtensionMemoryFootprint.capture().currentByteCount ?? -1
    }
}

/// The extension's side of the sdk's memory report
/// (SdkStartExtensionMemoryReport, sdk memory_report.go): what only this
/// process knows, read by the sdk at each write of the report, from its own
/// goroutine and from the callers of its writes. One task_info call and a
/// lock; it never calls into the sdk.
final class ExtensionMemoryReportHost: NSObject, SdkExtensionMemoryReportHostProtocol {
    /// The one host of this process's report.
    static let shared = ExtensionMemoryReportHost()

    /// The network path and the last stop's reason, which the provider sets.
    let state = ExtensionMemoryReportHostState()

    // fixed for the process's life, read once
    private let appVersion = ExtensionMemoryReportHostInfo.appVersion(
        shortVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        buildVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    )
    private let osVersion = ExtensionMemoryReportHostInfo.osVersion(ProcessInfo.processInfo.operatingSystemVersion)
    private let deviceModel = ExtensionMemoryReportHostInfo.hardwareModelIdentifier()

    func memoryReportHostJson() -> String {
        let footprint = ExtensionMemoryFootprint.capture()
        let (network, lastStopReason) = state.snapshot()
        return ExtensionMemoryReportHostInfo(
            appVersion: appVersion,
            osVersion: osVersion,
            deviceModel: deviceModel,
            network: network,
            lastStopReason: lastStopReason,
            footprintByteCount: footprint.currentByteCount,
            kernelPeakByteCount: footprint.kernelPeakByteCount,
            limitRemainingByteCount: footprint.limitRemainingByteCount
        ).json
    }
}

/// The extension's side of the sdk's startup trace
/// (SdkSetExtensionStartupTraceHost, sdk startup_trace.go): the footprint,
/// which the trace reads every 50 ms in the seconds after a tunnel start, and
/// os_log for the trace's [memory] lines (startup-trace, startup-census,
/// repeat-start). Notice, os_log's default level: `log stream` and a device's
/// live syslog show it without asking for more, and the lines outlive a
/// process killed before glog writes its files. One task_info call, or one
/// log call; it never calls into the sdk.
final class ExtensionStartupTraceHost: NSObject, SdkExtensionStartupTraceHostProtocol {
    private let logger: Logger

    init(logger: Logger) {
        self.logger = logger
    }

    func physicalFootprintByteCount() -> Int64 {
        ExtensionMemoryFootprint.capture().currentByteCount ?? -1
    }

    func memoryLogLine(_ line: String?) {
        guard let line else {
            return
        }
        logger.notice("\(line, privacy: .public)")
    }
}

/// Samples the two memory gauges that matter for the packet tunnel:
/// Go's soft-limit accounting and the kernel's physical-footprint ledger.
/// OSLog also retains the kernel lifetime peak and available-memory result
/// from that same task_info call, with explicit field availability. The SDK's
/// existing diagnostic log remains the paired current-footprint/Go snapshot.
final class ExtensionMemoryMonitor {
    private let logger: Logger
    private let queue = DispatchQueue(label: "network.ur.extension.memory")
    private var timer: DispatchSourceTimer?

    init(logger: Logger) {
        self.logger = logger
    }

    func start() {
        queue.sync {
            guard timer == nil else {
                return
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(
                deadline: .now() + .seconds(5),
                repeating: .seconds(5),
                leeway: .milliseconds(500)
            )
            timer.setEventHandler { [weak self] in
                self?.sampleOnQueue(event: "periodic")
            }
            self.timer = timer
            timer.activate()
        }
        sample(event: "initialized")
    }

    func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
        }
    }

    func sample(event: String) {
        queue.sync {
            sampleOnQueue(event: event)
        }
    }

    /// The first sample of an admitted memory-pressure warning's pair
    /// (SdkAdmitExtensionMemoryPressureSample). Its line carries
    /// pressure_skipped, the warnings before it that went unsampled.
    func samplePressure(event: String, pressureSkippedCount: Int64) {
        queue.sync {
            sampleOnQueue(event: event, pressureSkippedCount: pressureSkippedCount)
        }
    }

    private func sampleOnQueue(event: String, pressureSkippedCount: Int64? = nil) {
        let footprint = ExtensionMemoryFootprint.capture()
        var line = footprint.logLine(event: event) { event, currentByteCount in
            guard let pressureSkippedCount else {
                return SdkRecordExtensionMemorySample(event, currentByteCount)
            }
            return SdkRecordExtensionMemoryPressureSample(event, currentByteCount, pressureSkippedCount)
        }
        if footprint.currentByteCount == nil, let pressureSkippedCount {
            // the SDK formats the count only beside a footprint it can pair
            line += " pressure_skipped=\(pressureSkippedCount)"
        }
        logger.info("\(line, privacy: .public)")
    }
}
