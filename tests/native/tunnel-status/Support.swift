// App types the real sources reach, substituted at their existing names, and
// the driver's checks.
import Foundation

enum AppStartupMode {
    case production, hardwareNoVPN
    var allowsVPNProfileSystemAccess: Bool { self == .production }
}

enum HardwareNoVPNLaunchContract {
    static var current: AppStartupMode = .production
}

enum TunnelIntentStore {
    static let sourceApp = "fixture-app"
    static func startOptions(source: String) -> [String: NSObject] {
        ["fixture-source": source as NSString]
    }
    static func endAppInitiatedStop() {}
}

enum AppClientInfo {
    static let deviceType = "fixture-device"
    static let bundleAppVersion = "0.0.0"
    static let buildDistribution = "fixture"
}

/// What the sidecar in the app's process may use beside the provider
/// (Shared/Sidecar/Core/SidecarAppConnection.swift).
enum SidecarAppConnection {
    static let memoryByteCount: Int64 = 128 * 1024 * 1024
}

struct RpcSession {
    let serverPem: String
    let clientCertPem: String
    let hostPort: String
}

enum ProvideControlMode: String {
    case Auto = "auto"
    case Always = "always"
    case Network = "network"
    case Never = "never"
}

enum Checks {
    static var failures = 0
    static var count = 0
    static func expect(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String) {
        count += 1
        if !condition() {
            failures += 1
            fputs("FAIL: \(message())\n", stderr)
        }
    }
    static func finish(_ name: String) {
        guard failures == 0 else {
            fputs("\(name): \(failures) of \(count) checks failed\n", stderr)
            exit(1)
        }
        print("\(name): \(count) checks passed")
    }
}
