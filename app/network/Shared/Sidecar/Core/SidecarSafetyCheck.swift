//
//  SidecarSafetyCheck.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

/// The runtime of the check behind Automatic approvals. The app carries ONNX
/// Runtime's library (URnetworkSafetyCheck) and the sdk drives it in the app's
/// process, from the first request on that needs it.
enum SidecarSafetyCheck {
    /// Where the library lies among the app's own frameworks.
    static let libraryName = "onnxruntime.framework/onnxruntime"

    /// Nil for an app without the library: Automatic approvals then says that
    /// agents on this device always ask.
    static func open() -> SdkSidecarSafetyClassifierHostProtocol? {
        guard let frameworks = Bundle.main.privateFrameworksPath else { return nil }
        var error: NSError?
        let check = SdkNewSidecarSafetyChecker(
            (frameworks as NSString).appendingPathComponent(libraryName), 0, &error
        )
        if let error {
            NSLog("sidecar: no check for automatic approvals on this device: %@", error.localizedDescription)
            return nil
        }
        return check
    }
}
