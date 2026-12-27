//
//  TeamAddressMovesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What a save that changes a role does to the addresses of the Team's devices
/// (DESIGN-UI TM6).
struct TeamAddressMovesTests {

    private func device(_ name: String) -> TeamRulesScreen.Subject {
        .init(
            memberId: "m1", email: "kim@example.test", isMe: false, deviceId: "d-" + name, deviceName: name,
            isRecovery: false
        )
    }

    private func move(
        _ name: String, roleId: String = "", roleName: String = "", isWaiting: Bool = false
    ) -> TeamRulesScreen.AddressMove {
        .init(
            device: device(name), address: "100.64.1.2", roleId: roleId, roleName: roleName, range: "100.64.2.0/24",
            isWaiting: isWaiting
        )
    }

    @Test func eachDeviceSaysWhereItsAddressGoes() {
        let words = [
            move("a", roleId: SdkSidecarTeamRoleAdmin), move("a", roleName: "build"), move("a"),
            move("a", roleName: "build", isWaiting: true),
        ].map(TeamAddressMovesWords.effect)
        #expect(Set(words).count == words.count)
        #expect(words.allSatisfy { $0.contains("100.64.1.2") && $0.contains("100.64.2.0/24") })
        #expect(words[1].contains("build"))
    }

    /// Nothing moves before every device can: those to update are named, and no
    /// address is said to change.
    @Test func devicesToUpdateComeFirst() {
        let stays = TeamRulesScreen.AddressMoves(
            stateId: SdkSidecarTeamAddressesStay, updates: [device("nas")], hasMoreUpdates: true, moves: [move("b")],
            moveCount: 1
        )
        #expect(TeamAddressMovesWords.notes(stays) == [sidecarText("team_role_moves_update")])
        #expect(TeamAddressMovesWords.rows(stays).count == 1)
        #expect(TeamAddressMovesWords.rows(stays).first?.effect == nil)
        #expect(TeamAddressMovesWords.after(stays) == [sidecarText("team_role_moves_more")])
    }

    /// The save that turns it on for good says so, and only a device that moves
    /// connects again.
    @Test func whatASaveTurnsOnIsSaid() {
        var turnsOn = TeamRulesScreen.AddressMoves(stateId: SdkSidecarTeamAddressesTurnOn)
        #expect(TeamAddressMovesWords.notes(turnsOn) == [sidecarText("team_role_moves_save")])
        #expect(TeamAddressMovesWords.after(turnsOn).isEmpty)
        turnsOn.moves = [move("a", isWaiting: true)]
        turnsOn.moveCount = 1
        #expect(TeamAddressMovesWords.after(turnsOn).isEmpty)
        turnsOn.moves = [move("a")]
        #expect(TeamAddressMovesWords.after(turnsOn) == [sidecarText("team_addresses_reconnect")])
        turnsOn.moveCount = 5
        #expect(TeamAddressMovesWords.after(turnsOn).first == sidecarText("team_rules_effects_more", 4.formatted()))
    }

    /// It is part of what Save agrees to, and what this app has no words for
    /// can't be agreed to.
    @Test func saveAgreesToTheAddressesToo() {
        var change = TeamRulesScreen.Change(
            id: 1, changeId: SdkSidecarTeamRulesPeople, stateId: SdkSidecarTeamRulesStepConfirm, added: [], removed: [],
            leftOut: [], errorId: ""
        )
        let without = TeamRulesReviewWords.asked(change)
        change.addresses = .init(stateId: SdkSidecarTeamAddressesMove, moves: [move("a")], moveCount: 1)
        #expect(TeamRulesReviewWords.asked(change) != without)
        #expect(TeamRulesReviewWords.isTold(change))
        change.addresses = .init(stateId: "newer")
        #expect(!TeamRulesReviewWords.isTold(change))
    }
}
