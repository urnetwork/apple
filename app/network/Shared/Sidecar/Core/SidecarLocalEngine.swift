//
//  SidecarLocalEngine.swift
//  URnetwork
//

import Foundation
import Metal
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

    /// What the library computes on the graphics chip with, where the app has
    /// it beside the library: the Mac's does through WebGPU, the iPhone's
    /// through Metal alone.
    static let dawnName = "libwebgpu_dawn.dylib"

    /// The graphics chip, "" where models run on the processor alone: a Mac
    /// with an Intel processor, and the simulator.
    private static var gpu: String {
        #if arch(arm64) && !targetEnvironment(simulator)
        return MTLCreateSystemDefaultDevice()?.name ?? ""
        #else
        return ""
        #endif
    }

    /// Nil for an app without the library: the model page then says that
    /// models can't run here, before a person downloads one.
    static func open() -> SdkSidecarLocalInferenceHostProtocol? {
        guard let frameworks = Bundle.main.privateFrameworksPath else { return nil }
        let arguments = SdkSidecarLocalEngineArgs()
        arguments.libraryPath = (frameworks as NSString).appendingPathComponent(libraryName)
        arguments.memoryByteCount = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        let dawnPath = (frameworks as NSString).appendingPathComponent(dawnName)
        if FileManager.default.fileExists(atPath: dawnPath) {
            arguments.dawnPath = dawnPath
        }
        // The sdk has the chip prove itself before it runs a model, and again
        // after each update of the system, which brings its driver.
        arguments.gpu = gpu
        arguments.gpuDriver = ProcessInfo.processInfo.operatingSystemVersionString
        var error: NSError?
        let engine = SdkNewSidecarLocalEngineOnGpu(arguments, &error)
        if let error {
            NSLog("sidecar: no engine for models on this device: %@", error.localizedDescription)
            return nil
        }
        return engine
    }
}
