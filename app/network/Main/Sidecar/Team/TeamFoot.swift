//
//  TeamFoot.swift
//  URnetwork
//
//  The foot of a Team or a Bridge page: its one act, and over it what stands
//  in the way or what went wrong with it.
//

import SwiftUI

struct TeamFoot: View {
    let note: String?
    let action: KitAction
    var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let note, !note.isEmpty {
                KitNote(text: note)
                    // it came while the person was at the button
                    .onAppear { KitAnnouncement.say(note) }
            }
            KitButton(action: action, weight: .primary, isFullWidth: true, isBusy: isBusy)
        }
    }
}

/// What a sheet that has no more to ask ends with.
struct TeamDone: View {
    let run: () -> Void

    var body: some View {
        KitButton(
            action: KitAction(label: String(localized: "Done"), run: run),
            weight: .primary,
            isFullWidth: true
        )
    }
}
