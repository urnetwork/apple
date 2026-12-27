//
//  DeviceUnlock.swift
//  URnetwork
//

import LocalAuthentication

/// The device's own unlock: Face ID, Touch ID or its passcode.
enum DeviceUnlock {
    /// False too for a device that has no passcode: nobody was asked. `words`
    /// say in the system's prompt what it is for.
    static func ask(_ words: String) async -> Bool {
        let context = LAContext()
        // no earlier unlock counts for it
        context.touchIDAuthenticationAllowableReuseDuration = 0
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: words)) ?? false
    }
}
