//
//  DeviceUnlock.swift
//  URnetwork
//

import LocalAuthentication

/// The device's own unlock: Face ID, Touch ID or its passcode.
enum DeviceUnlock {
    /// Nobody set one up here, so the system has nothing to ask for. Any other
    /// failure is no reason to do without it.
    static var isMissing: Bool {
        var error: NSError?
        let canAsk = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        return isMissing(canAsk: canAsk, error: error)
    }

    static func isMissing(canAsk: Bool, error: NSError?) -> Bool {
        !canAsk && error?.domain == LAError.errorDomain && error?.code == LAError.passcodeNotSet.rawValue
    }

    /// False too where the device has none (`isMissing`): nobody was asked.
    /// `words` say in the system's prompt what it is for.
    static func ask(_ words: String) async -> Bool {
        let context = LAContext()
        // no earlier unlock counts for it
        context.touchIDAuthenticationAllowableReuseDuration = 0
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: words)) ?? false
    }
}
