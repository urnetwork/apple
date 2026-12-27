//
//  PrivacyTeamFlags.swift
//  URnetwork
//
//  Settings > Privacy: the entries of the Team's record that hold a value which
//  somebody redacted, flagged to the person as their author or as one who may
//  erase them (DESIGN-COMPUTE 37.21).
//

import SwiftUI
import URnetworkSdk

extension PrivacyScreen {
    /// One flagged entry. Nothing in it is the value, or says whose list has it.
    struct TeamFlag: Identifiable {
        /// the key that opens its page, which no other row of Privacy has
        var id: String { "flag " + entryId }
        let entryId: String
        /// the log it is in
        let logId: String
        /// the entry's fields that hold the value, as the record names them
        let fields: [String]
        /// the person may erase it, else others alone
        let canErase: Bool
    }

    static func teamFlags(_ list: SdkSidecarPrivacyTeamFlagList?) -> [TeamFlag] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            TeamFlag(
                entryId: $0.entryId, logId: $0.logId, fields: $0.fields.map(sidecarStrings) ?? [],
                canErase: $0.canErase
            )
        }
    }
}

struct PrivacyTeamFlagSection: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: PrivacyScreen
    let onOpen: (String) -> Void

    var body: some View {
        if !screen.teamFlags.isEmpty {
            KitSection(title: sidecarText("private_flags_title"), note: PrivacyTeamFlagWords.more(screen)) {
                KitRows(rows: screen.teamFlags) { flag in
                    KitRow(
                        title: PrivacyTeamFlagWords.title(flag),
                        supporting: PrivacyTeamFlagWords.fields(flag),
                        end: .go(),
                        isSelected: flag.id == besideId,
                        action: { onOpen(flag.id) }
                    )
                }
            }
        }
    }
}

/// One entry: what holds the value, and the way to erase it, or who can.
struct PrivacyTeamFlagPage: View {
    let flag: PrivacyScreen.TeamFlag
    /// opens what would go. Nothing is erased before the yes there
    let onErase: (RecordEraseTarget) -> Void

    var body: some View {
        KitScreen(title: sidecarText("private_flags_title")) {
            KitSection(note: PrivacyTeamFlagWords.fields(flag)) {
                KitCode(text: flag.entryId)
            }
            if flag.canErase {
                KitSection {
                    KitButton(
                        action: KitAction(label: sidecarText("record_erase_menu"), isDanger: true) {
                            onErase(.teamEntry(logId: flag.logId, entryId: flag.entryId))
                        }
                    )
                }
            } else {
                KitPageNote(sidecarText("private_flag_others"))
            }
        }
    }
}

enum PrivacyTeamFlagWords {
    static func title(_ flag: PrivacyScreen.TeamFlag) -> String {
        sidecarText("private_flag_entry", sidecarAddress(flag.entryId))
    }

    static func fields(_ flag: PrivacyScreen.TeamFlag) -> String? {
        flag.fields.isEmpty
            ? nil : sidecarText("private_flag_fields", flag.fields.map(sidecarAddress).formatted(.list(type: .and)))
    }

    /// Those that aren't listed.
    static func more(_ screen: PrivacyScreen) -> String? {
        screen.teamFlags.isEmpty || screen.teamFlagMoreCount == 0
            ? nil : sidecarText("private_flags_more", screen.teamFlagMoreCount)
    }
}
