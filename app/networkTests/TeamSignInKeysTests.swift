//
//  TeamSignInKeysTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The key that a Team signs in to its own provider with.
struct TeamSignInKeysTests {
    private func key(_ stateId: String) -> TeamSignInKeys.Key {
        .init(
            id: "k", stateId: stateId, madeAt: Date(timeIntervalSince1970: 1_800_000_000),
            endsAt: Date(timeIntervalSince1970: 1_800_086_400), pem: "public", canUse: false
        )
    }

    private func change(_ actId: String, isKeyFresh: Bool = false, refusalId: String = "") -> TeamProviderChange {
        .init(
            id: 1, actId: actId, stateId: SdkSidecarTeamStepConfirm, isKeyFresh: isKeyFresh,
            refusal: TeamRefusal(id: refusalId, message: "")
        )
    }

    @Test func eachKeySaysHowItStands() {
        let ids = [SdkSidecarTeamKeyUsed, SdkSidecarTeamKeyNext, SdkSidecarTeamKeyPast]
        #expect(Set(ids.map { TeamSignInKeyWords.state(key($0)) }).count == ids.count)
    }

    /// A switch before the provider has the new key locks everybody out, so a
    /// new one says more.
    @Test func switchingToANewKeySaysMore() {
        #expect(change(SdkSidecarTeamSignInUseKey).effects.count == 1)
        #expect(change(SdkSidecarTeamSignInUseKey, isKeyFresh: true).effects.count == 2)
        #expect(change(SdkSidecarTeamSignInUseKey).act != nil)
        #expect(change(SdkSidecarTeamSignInNewKey).act != nil)
    }

    @Test func aRefusalSaysWhatToDo() {
        let ids = [SdkSidecarTeamErrorKeyGone, SdkSidecarTeamErrorKeyWaits]
        #expect(Set(ids.compactMap { change(SdkSidecarTeamSignInUseKey, refusalId: $0).refusalWords }).count == ids.count)
    }
}
