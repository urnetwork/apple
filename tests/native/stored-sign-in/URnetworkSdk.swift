// A synthetic URnetworkSdk with the local state's stored sign-in as the sdk
// hands it to Swift through gomobile (Sdk.objc.h): a checked read of the auth
// snapshot that can fail, the stored jwt, which reads as none when its file
// cannot be read, and its parse. It keeps the state in memory: the readers'
// decisions are what test-stored-sign-in-read_test.go checks. Synthetic
// values only.

import Foundation

public struct SdkFixtureError: Error {
    let reason: String
}

/// The stored jwt's claims the app reads (sdk ByJwt).
public final class SdkByJwt {
    public let networkName: String
    public let pro: Bool

    init(networkName: String, pro: Bool) {
        self.networkName = networkName
        self.pro = pro
    }
}

/// One generation of the stored auth (sdk LocalAuthStateSnapshot): empty
/// only when no credential and no instance is stored.
public final class SdkLocalAuthStateSnapshot {
    private let byJwt: String
    private let byClientJwt: String
    private let instanceId: String

    init(byJwt: String, byClientJwt: String, instanceId: String) {
        self.byJwt = byJwt
        self.byClientJwt = byClientJwt
        self.instanceId = instanceId
    }

    public func getEmpty() -> Bool {
        byJwt.isEmpty && byClientJwt.isEmpty && instanceId.isEmpty
    }

    public func getByJwt() -> String {
        byJwt
    }

    public func getByClientJwt() -> String {
        byClientJwt
    }
}

/// The local state's stored sign-in (sdk LocalState). A synthetic jwt reads
/// "synthetic-jwt:<network name>:<pro or free>"; anything else does not
/// parse, as a malformed or missing token does not.
public final class SdkLocalState {
    public var byJwt = ""
    public var byClientJwt = ""
    public var instanceId = ""
    // the auth file cannot be read (sdk: a checked read's storage error)
    public var unavailable = false

    public init() {}

    public func getAuthStateSnapshot() throws -> SdkLocalAuthStateSnapshot {
        if unavailable {
            throw SdkFixtureError(reason: "read auth snapshot")
        }
        return SdkLocalAuthStateSnapshot(byJwt: byJwt, byClientJwt: byClientJwt, instanceId: instanceId)
    }

    // the sdk answers no jwt when the file cannot be read
    public func getByJwt() -> String {
        unavailable ? "" : byJwt
    }

    public func parseByJwt() throws -> SdkByJwt {
        let parts = getByJwt().split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "synthetic-jwt", !parts[1].isEmpty,
              parts[2] == "pro" || parts[2] == "free" else {
            throw SdkFixtureError(reason: "parse jwt")
        }
        return SdkByJwt(networkName: String(parts[1]), pro: parts[2] == "pro")
    }
}
