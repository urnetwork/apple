// SPDX-License-Identifier: MPL-2.0
//
// App services at their existing type boundaries; the gateway and the intent
// store compile unchanged from production.
import Foundation

enum AppStartupMode: CaseIterable {
    case production, hardwareNoVPN
    var allowsVPNProfileSystemAccess: Bool { self == .production }
}

enum HardwareNoVPNLaunchContract {
    static var current: AppStartupMode = .production
}

/// The shared store of this run only, in place of the App Group.
enum DiagnosticsLogContract {
    static let appGroupIdentifier = "example.app-stop-mark-test.\(ProcessInfo.processInfo.processIdentifier)"
}
