//
//  LeftStorageGroup.swift
//  URnetwork
//
//  The last group of Storage and of the first set-up page: what an earlier
//  sign-out left on this device, each with its Delete.
//

import SwiftUI

struct LeftStorageGroup: View {
    var body: some View {
        // the set-up page has it too, before there is a network
        SidecarScreen(isPart: true, on: .opened(LeftStorageController.init)) { screen, controller in
            LeftStorageRows(rows: screen?.rows ?? []) { controller?.delete($0) }
        }
    }
}

private struct LeftStorageRows: View {
    let rows: [LeftStorage]
    let onDelete: (String) -> Void

    @State private var confirmation: KitConfirmation?

    var body: some View {
        // always there: a part without a view never appears, and its
        // controller would not start
        VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                KitSection(title: sidecarText("storage_on_this_device")) {
                    KitGroup {
                        ForEach(rows) { row in
                            KitRow(
                                title: sidecarText("storage_left_row"),
                                supporting: row.line,
                                end: row.isDeleting ? .busy : .act(ask(row))
                            )
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitConfirmation($confirmation)
    }

    private func ask(_ row: LeftStorage) -> KitAction {
        let delete = KitAction(label: String(localized: "Delete"), isDanger: true) { onDelete(row.id) }
        return KitAction(label: delete.label, isDanger: true) {
            confirmation = KitConfirmation(
                title: sidecarText("storage_left_delete_title"),
                message: sidecarText("storage_left_delete_body"),
                action: delete
            )
        }
    }
}
