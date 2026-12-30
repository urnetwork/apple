//
//  AddAuthRequest.swift
//  URnetwork
//
//  AddAuth for the network that asked for it. An attempt at adding a sign-in
//  method belongs to the network signed in as it starts. Its request goes out
//  while the api holds that network's credential, and ends with it.
//
//  Apart from the api's protocol and the sdk's request this needs BrowserSso
//  alone, so test-add-auth-network_test.go runs it as it is.
//

import Foundation
import URnetworkSdk

extension UrApiServiceProtocol {

    /// AddAuth for an attempt that started while `networkId` was signed in.
    /// False, with nothing sent, when that network is not the signed-in one, or
    /// when the attempt's task was cancelled (its sheet closed).
    @MainActor
    func addAuth(_ args: SdkAddAuthArgs, askedBy networkId: String?) async throws -> Bool {
        guard !Task.isCancelled, let networkId, networkId == signedInNetworkId else {
            print("[add auth] not sent: the attempt ended, or its network is not signed in")
            return false
        }
        _ = try await addAuth(args)
        return true
    }
}

/// The network a credential is for, nil without one: signed out, or one that
/// names no network.
func networkIdOfByJwt(_ byJwt: String) -> String? {
    guard let networkId = BrowserSso.jwtClaim(byJwt, "network_id"), !networkId.isEmpty else {
        return nil
    }
    return networkId
}
