//
//  OutboxView.swift
//  URnetwork
//
//  The Outbox: what was written and not sent, what waits for an approval, what
//  did not go, and what is on its way. The app alone holds it, while it is
//  open.
//

import SwiftUI

struct OutboxView: View {
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: OutboxController.init) { outbox, _ in
            let shown = outbox.map { KitShown(body: $0.messages.rows.isEmpty ? .empty : .content) } ?? .loading
            KitScreen(title: sidecarText("burner_outbox")) {
                KitSection {
                    KitRead(
                        shown: shown,
                        words: burnerReadWords(shown, empty: sidecarText("burner_outbox_empty")),
                        onRetry: {}
                    ) {
                        KitRows(rows: outbox?.messages.rows ?? []) { message in
                            KitRow(
                                title: title(message),
                                supporting: burnerOwn(MailWords.subject(message.subject)),
                                end: .chip(OutboxWords.state(message.state), OutboxWords.tone(message.state)),
                                isSelected: open.selected == .kept(key: message.id),
                                supportingLines: 1,
                                action: { open(.kept(key: message.id)) }
                            )
                        }
                        KitNote(text: outbox?.isKept == true
                            ? sidecarText("burner_outbox_kept") : sidecarText("burner_outbox_line"))
                            .padding(.top, KitSpace.gap(.tight))
                    }
                }
            }
        }
    }

    private func title(_ message: OutboxScreen.Message) -> String {
        if message.recipients.isEmpty {
            return sidecarText("burner_no_recipient")
        }
        let more = message.recipientCount - message.recipients.count
        return message.recipients.map(burnerAddress).joined(separator: ", ")
            + (0 < more ? ", +" + more.formatted() : "")
    }
}
