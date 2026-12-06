// A synthetic URnetworkSdk with the one sdk call the tunnel's keychain stores
// make (TunnelKeychain.swift): the rpc session's key material, as gomobile
// hands it to Swift (Sdk.objc.h, SdkGenerateDeviceRpcKeyMaterial). Each call
// makes new synthetic material and counts it, so a test sees whether a start
// read a saved session or made a fresh one. Synthetic values only.

import Foundation

public final class SdkDeviceRpcKeyMaterial {
    private let serial: Int

    init(serial: Int) {
        self.serial = serial
    }

    public func getClientPem() -> String {
        "synthetic-client-key-\(serial)"
    }

    public func getClientCertPem() -> String {
        "synthetic-client-cert-\(serial)"
    }

    public func getServerPem() -> String {
        "synthetic-server-key-\(serial)"
    }

    public func getServerCertPem() -> String {
        "synthetic-server-cert-\(serial)"
    }
}

private let generatedLock = NSLock()
private var generated = 0

/// How many times key material was made.
public func SdkSyntheticGeneratedKeyMaterialCount() -> Int {
    generatedLock.lock()
    defer { generatedLock.unlock() }
    return generated
}

public func SdkGenerateDeviceRpcKeyMaterial(_ error: NSErrorPointer) -> SdkDeviceRpcKeyMaterial? {
    generatedLock.lock()
    defer { generatedLock.unlock() }
    generated += 1
    return SdkDeviceRpcKeyMaterial(serial: generated)
}
