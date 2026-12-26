//
//  StoredSignInRead.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

// The stored sign-in, read from the local state's files on the device work
// queue and handed to the main actor (DeviceManager.updateParsedJwt and
// initializeStoredAuthentication, through readOnDeviceWorkQueue). The local
// state reads each file under its auth lock, which a write holds through its
// sync to disk (a jwt refresh, a sign-in, a sign-out's wipe), so a read on
// the main actor waited for that sync: the residual of the launch hang
// (factury crash/ios ROOT-CAUSES I2). Nothing here may be called on the main
// actor (test-main-actor-device-io_test.go). The startup's read decides as
// the main actor decided when it read the snapshot itself
// (test-stored-sign-in-read_test.go).

/**
 * The stored sign-in's jwt, parsed and as stored, which the manager shows.
 * The bring-up reads the same for the device it publishes (DeviceBringUp.run).
 * Unchecked: the parsed jwt is a gomobile proxy callable from any thread,
 * which no one else holds.
 */
struct StoredJwtRead: @unchecked Sendable {
    // nil when the stored jwt does not parse, or none is stored
    let parsedJwt: SdkByJwt?
    let storedByJwt: String

    static func read(_ localState: SdkLocalState) -> StoredJwtRead {
        StoredJwtRead(parsedJwt: try? localState.parseByJwt(), storedByJwt: localState.getByJwt())
    }
}

/**
 * What the startup finds in the stored authentication, from one checked read
 * of the local state's auth snapshot, for the main actor to decide on.
 */
enum StoredAuthenticationRead: Equatable, Sendable {
    // the checked read failed: the saved session stays, and the startup can
    // be retried
    case unavailable
    // no client credential is stored: sign in. Nothing is stored, or a
    // sign-in that ended before its client was stored, as when the app was
    // closed meanwhile. A retry reads the same store and never finds one, so
    // the next sign-in replaces what is stored
    case signIn
    // the device's client credential, which the startup brings a device up
    // with
    case client(String)

    static func read(_ localState: SdkLocalState) -> StoredAuthenticationRead {
        let snapshot: SdkLocalAuthStateSnapshot
        do {
            snapshot = try localState.getAuthStateSnapshot()
        } catch {
            return .unavailable
        }
        let clientJwt = snapshot.getByClientJwt()
        guard !clientJwt.isEmpty else {
            return .signIn
        }
        return .client(clientJwt)
    }
}
