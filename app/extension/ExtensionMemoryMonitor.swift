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
