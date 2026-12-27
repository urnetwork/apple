//
//  KeysLossTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What may lose its keys for good with a device, a person or a role: it is
/// named before the yes, and a removal that needs a yes of its own to it can't
/// be confirmed without.
struct KeysLossTests {

    private let inbox = InboxKeysLoss(kindId: SdkSidecarInboxKindGroup, keysId: SdkSidecarInboxKeysNobody)
    private let project = InboxKeysLoss(
        kindId: SdkSidecarInboxKindMoved, keysId: SdkSidecarInboxKeysNobody, name: "sidecar"
    )

    @Test func eachIsNamed() {
        let kinds = [
            SdkSidecarInboxKindGroup, SdkSidecarInboxKindAdmin, SdkSidecarInboxKindRecord, SdkSidecarInboxKindMoved,
        ].map { InboxKeysWords.title(.init(kindId: $0, keysId: "")) }
        #expect(Set(kinds).count == kinds.count)
        #expect(InboxKeysWords.title(project) == "sidecar")
    }

    @Test func whatBecomesOfItIsSaid() {
        let states = [
            SdkSidecarInboxKeysWaiting, SdkSidecarInboxKeysNobody, SdkSidecarInboxKeysOthers, SdkSidecarInboxKeysUnhanded,
        ].map { InboxKeysWords.effect(.init(kindId: SdkSidecarInboxKindGroup, keysId: $0)) }
        #expect(Set(states).count == states.count)
        // what was moved into a project is no inbox
        #expect(InboxKeysWords.effect(project) != InboxKeysWords.effect(inbox))
        // one of a newer sdk is never said to be harmless
        #expect(InboxKeysWords.effect(.init(kindId: SdkSidecarInboxKindGroup, keysId: "newer"))
            == sidecarText("inbox_keys_others"))
        // nor one that belongs to the other kind
        #expect(InboxKeysWords.effect(.init(kindId: SdkSidecarInboxKindGroup, keysId: SdkSidecarInboxKeysUnread))
            == sidecarText("inbox_keys_others"))
        #expect(InboxKeysWords.effect(.init(kindId: SdkSidecarInboxKindMoved, keysId: SdkSidecarInboxKeysUnhanded))
            == sidecarText("inbox_keys_moved_others"))
    }

    // MARK: a person who is removed, or gets another role

    private func removal(_ keys: TeamPeopleScreen.LostKeys, canConfirm: Bool = false) -> TeamPeopleScreen.Removal {
        .init(
            id: 1, memberId: "m1", email: "kim@example.test", stateId: SdkSidecarTeamStepConfirm, signaturesNeeded: 1,
            needsOwner: false, deviceCount: 1, agentCount: 0, projectCount: 0, keys: keys, canConfirm: canConfirm,
            signatureId: "", doesKeyStillAdmit: false, refusal: nil
        )
    }

    /// What is lost is part of what the person reads, and the yes to it isn't,
    /// or they would have to read all of it again for it.
    @Test func theRemovalIsOfWhatItLoses() throws {
        let harmless = try #require(removal(.init()).asked)
        let losing = try #require(removal(.init(losses: [inbox], asks: true)).asked)
        #expect(losing != harmless)
        #expect(losing.contains { $0.contains(InboxKeysWords.effect(inbox)) })
        #expect(removal(.init(losses: [inbox], asks: true, isAccepted: true), canConfirm: true).asked == losing)
        #expect(removal(.init(losses: [inbox, project], asks: true)).asked != losing)
    }

    // MARK: a device that is removed

    @Test func aDevicesPlanNamesWhatItMayLose() {
        var row = OtherDevicesScreen.PlanRow(
            id: "a", version: 1, effectId: SdkSidecarRevokeEffectLose, kindId: SdkSidecarRevokeKindInbox, name: "",
            idText: "0001", canChoose: false, isOn: false, loss: inbox
        )
        #expect(OtherDevicesWords.title(row) == sidecarText("inbox_keys_group"))
        #expect(OtherDevicesWords.detail(row) == sidecarText("inbox_keys_nobody"))
        #expect(OtherDevicesWords.effect(row.effectId) == sidecarText("other_device_lose"))
        // it is not said of what stays as it is
        #expect(OtherDevicesWords.effect(row.effectId) != OtherDevicesWords.effect(SdkSidecarRevokeEffectStands))
        row.loss = nil
        #expect(OtherDevicesWords.detail(row) == sidecarAddress("0001"))
    }

    /// Only where it comes true, and nothing for what this build doesn't know.
    @Test func aRemovedDevicesAppIsSaidToBeSignedOutWhereItIs() {
        #expect(OtherDevicesWords.signOut(SdkSidecarSignOutHintEnds) == sidecarText("other_device_signs_out"))
        #expect(OtherDevicesWords.signOut(SdkSidecarSignOutHintUnless) == sidecarText("other_device_signs_out_unless"))
        #expect(OtherDevicesWords.signOut(SdkSidecarSignOutHintNone) == nil)
        #expect(OtherDevicesWords.signOut("newer") == nil)
    }

    /// The question before a request's device is revoked says the same of it.
    @Test func aRevokedDevicesAppIsSaidToBeSignedOutToo() {
        var approval = PendingApproval.asked(text: "")
        #expect(PendingApprovalWords.revokeEffect(approval) == sidecarText("other_device_lost_effect"))
        approval.signOutHintId = SdkSidecarSignOutHintEnds
        let words = PendingApprovalWords.revokeEffect(approval)
        #expect(words.contains(sidecarText("other_device_lost_effect")))
        #expect(words.contains(sidecarText("other_device_signs_out")))
    }

    /// The core's own sentence is English, and says less than what to do.
    @Test func aRemovalThatWouldLoseMoreAsksToLookAgain() {
        #expect(TeamRefusal(id: SdkSidecarTeamErrorInboxKeys, message: "held")?.words == sidecarText("team_error_changed"))
    }

    // MARK: this device's own sign-out

    @Test func aSignOutNamesEachAndNeverSaysNothingWhereItCannotTell() throws {
        var screen = SignOutScreen(stepId: SignOutStep.ask)
        let harmless = try #require(screen.asked)
        screen.losses = InboxKeysWords.lines([inbox, project])
        #expect(screen.lines.contains(sidecarText("other_device_lose")))
        #expect(screen.losses.allSatisfy(screen.lines.contains))
        #expect(screen.asked != harmless)
        screen.losses = []
        screen.isLossesUnread = true
        #expect(screen.lines.contains(sidecarText("sign_out_lost_unread")))
    }
}
