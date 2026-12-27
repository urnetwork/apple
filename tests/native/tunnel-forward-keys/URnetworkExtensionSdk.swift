// A synthetic URnetworkExtensionSdk with what the tunnel's store of forwarding
// keys (app/extension/TunnelForwardKeyStore.swift) names: the protocol, the
// answer and the sdk's numbers (device_sidecar_forward_keystore.go), as
// gomobile hands them to Swift.

import Foundation

public let SdkSidecarForwardKeyStoreFailed: Int32 = 0
public let SdkSidecarForwardKeyStoreOk: Int32 = 1
public let SdkSidecarForwardKeyStoreLocked: Int32 = 4
public let SdkSidecarForwardSecretFailed: Int32 = 0
public let SdkSidecarForwardSecretPresent: Int32 = 2
public let SdkSidecarForwardSecretAbsent: Int32 = 3
public let SdkSidecarForwardSecretLocked: Int32 = 4

@objc public final class SdkSidecarForwardSecret: NSObject {
    @objc public var status: Int32 = 0
    @objc public var valueBase64: String = ""
}

@objc public protocol SdkSidecarForwardKeyStoreProtocol {
    func putSecret(_ name: String?, valueBase64: String?) -> Int32
    func getSecret(_ name: String?) -> SdkSidecarForwardSecret?
    func deleteSecret(_ name: String?) -> Int32
}
