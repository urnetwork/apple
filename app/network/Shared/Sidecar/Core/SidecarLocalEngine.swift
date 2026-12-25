//
//  SidecarLocalEngine.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

/// The engine for AI models on the device itself. The app carries LiteRT-LM's
/// library (URnetworkLocalEngine) and the sdk drives it in the app's process.
enum SidecarLocalEngine {
    /// Where the library lies among the app's own frameworks.
    #if os(iOS)
    static let libraryName = "CLiteRTLM.framework/CLiteRTLM"
    #else
    static let libraryName = "libCLiteRTLM_mac.dylib"
    #endif

    /// Nil for an app without the library: the model page then says that
    /// models can't run here, before a person downloads one.
    static func open() -> SdkSidecarLocalInferenceHostProtocol? {
        guard let frameworks = Bundle.main.privateFrameworksPath else { return nil }
        var error: NSError?
        let engine = SdkNewSidecarLocalEngine(
            (frameworks as NSString).appendingPathComponent(libraryName),
            Int64(clamping: ProcessInfo.processInfo.physicalMemory),
            &error
        )
        if let error {
            NSLog("sidecar: no engine for models on this device: %@", error.localizedDescription)
            return nil
        }
        return engine
    }
}
