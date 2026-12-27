//
//  TeamKeysLoss.swift
//  URnetwork
//
//  What may be lost for good with a person's devices, whole and before the yes
//  to a removal or to another role. Where the sdk asks for it, a yes of its own
//  stands under it, and the button waits for that one.
//

import SwiftUI

struct TeamKeysLoss: View {
    let keys: TeamPeopleScreen.LostKeys
    /// the words of the yes
    let yes: String
    let isEnabled: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        if !keys.losses.isEmpty || keys.asks {
            KitSection(title: sidecarText("team_loses_title")) {
                InboxKeysRows(losses: keys.losses)
                if keys.asks {
                    KitGroup {
                        KitRow(
                            title: yes, end: .toggle(isOn: keys.isAccepted, onChange: onChange), isEnabled: isEnabled,
                            isWhole: true
                        )
                    }
                    .padding(.top, KitSpace.m)
                }
            }
        }
    }
}
