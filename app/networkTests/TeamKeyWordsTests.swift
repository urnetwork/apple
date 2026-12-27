//
//  TeamKeyWordsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Auth keys that let devices in without a question, and what let a device in.
struct TeamKeyWordsTests {
    private func key(
        name: String = "", isPreApproved: Bool = false, admitsUntil: Date? = nil, isOnlyAdmitting: Bool = false
    ) -> TeamAddScreen.AuthKey {
        .init(
            id: "0198c3e1-7f7a-7c11-9f63-2b1f2f0c9a10", isMine: false, uses: 1, maxUses: 5, expiresAt: nil,
            isEphemeral: false, name: name, role: nil, isPreApproved: isPreApproved, letInLeft: 4,
            admitsUntil: admitsUntil, isOnlyAdmitting: isOnlyAdmitting, canRevoke: true
        )
    }

    private func end(isKey: Bool, isLettingIn: Bool) -> TeamAddScreen.End {
        .init(
            id: 1, isKey: isKey, isLettingIn: isLettingIn, stateId: SdkSidecarTeamStepConfirm,
            doesKeyStillAdmit: false, refusal: nil
        )
    }

    /// A key without a name is told from another by its id.
    @Test func aKeyWithoutANameHasItsId() throws {
        #expect(TeamKeyWords.title(key()) == sidecarText("team_key_unnamed"))
        #expect(try #require(TeamKeyWords.line(key())).contains("0198c3e1"))
        #expect(TeamKeyWords.title(key(name: "Office")).contains("Office"))
        #expect(!(TeamKeyWords.line(key(name: "Office")) ?? "").contains("0198c3e1"))
    }

    /// Whoever sees the list sees which keys let devices in by themselves.
    @Test func aKeyThatLetsDevicesInSaysSo() throws {
        let short = sidecarText("team_key_lets_in_short")
        #expect(try #require(TeamKeyWords.line(key(isPreApproved: true))).contains(short))
        #expect(!(TeamKeyWords.line(key()) ?? "").contains(short))
        let until = key(isPreApproved: true, admitsUntil: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(TeamKeyWords.line(until) != TeamKeyWords.line(key(isPreApproved: true)))
    }

    /// Each kind of end says what stops with it.
    @Test func anEndSaysWhatStops() {
        let effects = [
            TeamKeyWords.effect(of: end(isKey: true, isLettingIn: true)),
            TeamKeyWords.effect(of: end(isKey: true, isLettingIn: false)),
            TeamKeyWords.effect(of: end(isKey: false, isLettingIn: false)),
        ]
        #expect(Set(effects).count == 3)
    }

    @Test func theSwitchSaysWhyItIsOff() {
        let ids = [SdkSidecarTeamKeyNeedsRole, SdkSidecarTeamKeyNoStorage, SdkSidecarTeamNotRole]
        #expect(Set(ids.compactMap(TeamKeyWords.preApprovedReason)).count == ids.count)
        #expect(TeamKeyWords.preApprovedReason("") == nil)
    }

    @Test func eachWayInHasItsWords() throws {
        let ids = [SdkSidecarLetInFirst, SdkSidecarLetInOwn, SdkSidecarLetInPerson, SdkSidecarLetInKey]
        let words = ids.compactMap { DeviceLetIn(wayId: $0, person: "ada@example.com", keyName: "Office").words }
        #expect(Set(words).count == ids.count)
        #expect(DeviceLetIn(wayId: "newer").words == nil)
        // a key that still lets devices in is worth a look
        let stands = DeviceLetIn(wayId: SdkSidecarLetInKey, person: "ada@example.com", isKeyStanding: true)
        #expect(try #require(stands.words).contains(sidecarText("device_let_in_key_stands")))
        #expect(try #require(stands.words).contains(sidecarText("team_key_unnamed")))
    }
}
