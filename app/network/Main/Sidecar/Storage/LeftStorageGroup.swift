//
//  LeftStorageGroup.swift
//  URnetwork
//
//  The last group of Storage and of the first set-up page: what is left on this
//  device and isn't in use. What this person may delete has its Delete, and
//  what somebody else left stands under it with who can.
//

import SwiftUI

struct LeftStorageGroup: View {
    var body: some View {
        // the set-up page has it too, before there is a network
        SidecarScreen(isPart: true, on: .opened(LeftStorageController.init)) { screen, controller in
            LeftStorageRows(screen: screen ?? LeftStorageScreen()) { controller?.delete($0) }
        }
    }
}

private struct LeftStorageRows: View {
    let screen: LeftStorageScreen
    let onDelete: (String) -> Void

    @State private var confirmation: KitConfirmation?

    var body: some View {
        // always there: a part without a view never appears, and its
        // controller would not start
        VStack(alignment: .leading, spacing: 0) {
            let title = sidecarText("storage_on_this_device")
            if !screen.own.isEmpty {
                KitSection(title: title, note: screen.startedOwn) { group(screen.own) }
            }
            // another person's are a card of their own, so that what is said of
            // them is of no other row
            if !screen.theirs.isEmpty {
                KitSection(title: screen.own.isEmpty ? title : nil, note: sidecarText("storage_left_person")) {
                    group(screen.theirs)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitConfirmation($confirmation)
    }

    private func group(_ rows: [LeftStorage]) -> some View {
        KitGroup {
            ForEach(rows) { row in
                KitRow(title: row.title, supporting: row.line, end: end(of: row))
            }
        }
    }

    private func end(of row: LeftStorage) -> KitEnd {
        if row.isDeleting { return .busy }
        return row.canDelete ? .act(ask(row)) : .none
    }

    private func ask(_ row: LeftStorage) -> KitAction {
        let delete = KitAction(label: String(localized: "Delete"), isDanger: true) { onDelete(row.id) }
        return KitAction(label: delete.label, isDanger: true) {
            confirmation = KitConfirmation(
                title: sidecarText("storage_left_delete_title"), message: row.whatGoes, action: delete
            )
        }
    }
}
