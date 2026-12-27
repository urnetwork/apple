//
//  TeamAddressMoves.swift
//  URnetwork
//
//  In the review of a save that changes a role (DESIGN-UI TM6): which devices
//  take another address with it, or which are to be updated before any does. The
//  save that turns this on for good says so.
//

import SwiftUI
import URnetworkSdk

struct TeamAddressMovesSection: View {
    let addresses: TeamRulesScreen.AddressMoves

    var body: some View {
        let notes = TeamAddressMovesWords.notes(addresses)
        let rows = TeamAddressMovesWords.rows(addresses)
        let after = TeamAddressMovesWords.after(addresses)
        if !notes.isEmpty || !rows.isEmpty {
            KitSection(title: sidecarText("team_addresses_title")) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ForEach(notes, id: \.self) { KitNote(text: $0) }
                    if !rows.isEmpty {
                        KitGroup {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                KitRow(title: row.device, supporting: row.effect, isWhole: true)
                            }
                        }
                    }
                    ForEach(after, id: \.self) { KitNote(text: $0) }
                }
            }
        }
    }
}

enum TeamAddressMovesWords {
    struct Row: Equatable {
        let device: String
        /// nil for a device to update
        var effect: String?
    }

    /// Over the rows.
    static func notes(_ addresses: TeamRulesScreen.AddressMoves) -> [String] {
        switch addresses.stateId {
        case SdkSidecarTeamAddressesStay: return [sidecarText("team_role_moves_update")]
        case SdkSidecarTeamAddressesTurnOn: return [sidecarText("team_role_moves_save")]
        default: return []
        }
    }

    static func rows(_ addresses: TeamRulesScreen.AddressMoves) -> [Row] {
        addresses.stateId == SdkSidecarTeamAddressesStay
            ? addresses.updates.map { .init(device: device($0)) }
            : addresses.moves.map {
                .init(device: $0.device.map(device) ?? sidecarText("approval_field_device"), effect: effect($0))
            }
    }

    /// Under them.
    static func after(_ addresses: TeamRulesScreen.AddressMoves) -> [String] {
        if addresses.stateId == SdkSidecarTeamAddressesStay {
            return addresses.hasMoreUpdates ? [sidecarText("team_role_moves_more")] : []
        }
        let more = addresses.moveCount - Int64(addresses.moves.count)
        return [
            0 < more ? sidecarText("team_rules_effects_more", more.formatted()) : nil,
            addresses.moves.contains { !$0.isWaiting } ? sidecarText("team_addresses_reconnect") : nil,
        ].compactMap { $0 }
    }

    /// All that a yes to the save agrees to of it.
    static func lines(_ addresses: TeamRulesScreen.AddressMoves) -> [String] {
        notes(addresses) + rows(addresses).map { $0.device + "\n" + ($0.effect ?? "") } + after(addresses)
    }

    /// This app has words for it.
    static func isTold(_ addresses: TeamRulesScreen.AddressMoves) -> Bool {
        [SdkSidecarTeamAddressesMove, SdkSidecarTeamAddressesTurnOn, SdkSidecarTeamAddressesStay]
            .contains(addresses.stateId)
    }

    static func effect(_ move: TeamRulesScreen.AddressMove) -> String {
        let address = sidecarAddress(move.address)
        let range = sidecarAddress(move.range)
        if move.isWaiting {
            return sidecarText("team_address_waits", address, range)
        }
        guard !move.roleId.isEmpty || !move.roleName.isEmpty else {
            return sidecarText("team_address_moves_out", address, range)
        }
        let role = move.roleId.isEmpty ? sidecarName(move.roleName) : TeamWords.role(move.roleId)
        return sidecarText("team_address_moves_to", address, role, range)
    }

    /// Whose it is stands beside it: two people's devices can have one name.
    private static func device(_ subject: TeamRulesScreen.Subject) -> String {
        KitRules.facts([TeamRulesWords.subject(subject), TeamRulesWords.facts(subject)]) ?? ""
    }
}
