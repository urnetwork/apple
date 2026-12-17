//
//  ExtensionMemoryReportHostInfo.swift
//  URnetworkVPN
//
//  The packet tunnel extension's part of the sdk's memory report (sdk
//  memory_report.go, owner 2026-12-17): what only this process knows, which
//  the sdk asks for at each write of memory-report.json and its summary,
//  memory-report.txt, in this process's log directory. "Send feedback with
//  logs" carries both files first, so one feedback answers the memory checks
//  of a profile: the device target within the Go soft limit, the footprint's
//  peak under the kill, how often the footprint brake engaged, and the exits
//  the quality window holds, with this context.
//
//  It holds the extension's release name, the os version and the hardware
//  model (the device spec the app sends the api already), the kinds of
//  interface the settled network path uses (the path line's), why the last
//  tunnel stop was asked for, and TASK_VM_INFO's footprint, lifetime peak and
//  limit remaining. Never an address, a name or an identifier.
//
//  Pure values, compiled into the extension and into the unit tests
//  (ExtensionMemoryReportHostInfoTests); ExtensionMemoryReportHost
//  (ExtensionMemoryMonitor.swift) hands it to the sdk.
//

import Foundation

/// The host's part of one memory report, as the one JSON object the sdk reads
/// (sdk memoryReportHost). A byte count that could not be read is nil, and
/// goes as -1.
struct ExtensionMemoryReportHostInfo: Equatable {
    var appVersion: String
    var osVersion: String
    var deviceModel: String
    var network: String
    var lastStopReason: String
    var footprintByteCount: Int64?
    var kernelPeakByteCount: Int64?
    var limitRemainingByteCount: Int64?

    /// The JSON object, "{}" when it cannot be written.
    var json: String {
        let object: [String: Any] = [
            "app_version": appVersion,
            "os_version": osVersion,
            "device_model": deviceModel,
            "network": network,
            "last_stop_reason": lastStopReason,
            "footprint_bytes": footprintByteCount ?? -1,
            "kernel_peak_bytes": kernelPeakByteCount ?? -1,
            "limit_remaining_bytes": limitRemainingByteCount ?? -1,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    /// The release name, `<YYYY.M.D>-<code>`, as the app names it
    /// (AppClientInfo.appVersion): the short version and the build code
    /// joined by "-", the short version alone without a code, and empty
    /// without a short version.
    static func appVersion(shortVersion: String?, buildVersion: String?) -> String {
        let short = (shortVersion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let build = (buildVersion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if short.isEmpty {
            return ""
        }
        if build.isEmpty {
            return short
        }
        return "\(short)-\(build)"
    }

    /// "18.2.1", or "18.2" without a patch version.
    static func osVersion(_ version: OperatingSystemVersion) -> String {
        if version.patchVersion == 0 {
            return "\(version.majorVersion).\(version.minorVersion)"
        }
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// The kinds of interface a settled path uses, as its path line names
    /// them (tunnelInterfaceTypeName), each once in the path line's fixed
    /// order and joined by ","; "none" without any. The same kinds always give
    /// the same network, whatever order the path lists them in.
    static func network(interfaceNames: [String]) -> String {
        let names = networkNameOrder.filter { interfaceNames.contains($0) }
        return names.isEmpty ? "none" : names.joined(separator: ",")
    }

    // the path line's order (TunnelPathDiagnostic)
    private static let networkNameOrder = ["wifi", "cellular", "wired", "other", "loopback"]

    /// The hardware model identifier, "iPhone15,2" on ios (utsname.machine)
    /// and "Mac15,7" on macOS (hw.model, since utsname.machine is the cpu
    /// there), as the app's device spec reads it; the simulator's model on the
    /// simulator.
    static func hardwareModelIdentifier() -> String {
        #if os(macOS)
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        if 0 < size {
            var machine = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.model", &machine, &size, nil, 0)
            return String(cString: machine)
        }
        return "Mac"
        #else
        if let simulatorModel = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulatorModel
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        #endif
    }
}

/// What changes while the extension runs: the settled network path and the
/// last stop's reason. Set from the provider's queues and read from the sdk's
/// goroutine, under one lock.
final class ExtensionMemoryReportHostState: @unchecked Sendable {
    private let lock = NSLock()
    private var network = ""
    private var lastStopReason = ""

    /// Sets the settled path's network, and says whether it switched: from
    /// one known network to another. The first network the process sees is
    /// no switch.
    @discardableResult
    func setNetwork(_ network: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let switched = !self.network.isEmpty && self.network != network
        self.network = network
        return switched
    }

    func setLastStopReason(_ lastStopReason: String) {
        lock.lock()
        defer { lock.unlock() }
        self.lastStopReason = lastStopReason
    }

    /// The network and the last stop's reason, read together.
    func snapshot() -> (network: String, lastStopReason: String) {
        lock.lock()
        defer { lock.unlock() }
        return (network, lastStopReason)
    }
}
