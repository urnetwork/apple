//
//  InboxEditSheet.swift
//  URnetwork
//
//  Edit inbox (DESIGN-UI B9): its name, whether All inboxes takes its mail,
//  and Delete address, which is asked about first.
//

import SwiftUI
import URnetworkSdk

struct InboxEditSheet: View {
    let address: String
    let onClose: (_ isDeleted: Bool) -> Void

    var body: some View {
        SidecarScreen(open: { InboxEditController($0, address: address) }) { screen, controller in
            InboxEditForm(screen: screen, controller: controller, onClose: onClose)
        }
    }
}

private struct InboxEditForm: View {
    let screen: InboxEditScreen?
    let controller: InboxEditController?
    let onClose: (_ isDeleted: Bool) -> Void

    @State private var confirmation: KitConfirmation?

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitSheet(heading: sidecarText("burner_edit_inbox")) {
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_unavailable")),
                skeletonCount: 2,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    fields(screen)
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        } foot: {
            BurnerSaid(words: said) {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { onClose(false) },
                    primary: KitAction(label: String(localized: "Save"), isEnabled: screen?.canSave == true) {
                        controller?.save()
                    },
                    isBusy: screen?.isRunning(SdkSidecarMailInboxActSave) == true
                )
            }
        }
        .kitConfirmation($confirmation)
        .onChange(of: screen?.isSaved) { isSaved in
            if isSaved == true {
                controller?.dismissTask()
                onClose(false)
            }
        }
        .onChange(of: screen?.isDeleted) { isDeleted in
            if isDeleted == true {
                onClose(true)
            }
        }
    }

    @ViewBuilder
    private func fields(_ screen: InboxEditScreen) -> some View {
        let isEnabled = screen.canEdit && !screen.task.isRunning
        KitNote(text: burnerAddress(screen.address))
            .padding(.top, KitSpace.gap(.tight))
        KitSection {
            BurnerEditField(
                label: sidecarText("burner_inbox_name"),
                begins: screen.name,
                isEnabled: isEnabled
            ) { controller?.editName($0) }
                // filled again only when the sdk says so, and otherwise the
                // person's
                .id(screen.fillNumber)
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_inbox_in_all"),
                    end: .toggle(isOn: screen.isInAllInboxes) { controller?.setInAllInboxes($0) },
                    isEnabled: isEnabled
                )
            }
        }
        if screen.canDelete || screen.isRunning(SdkSidecarMailInboxActDelete) {
            KitSection {
                KitButton(
                    action: delete(screen),
                    weight: .text,
                    isBusy: screen.isRunning(SdkSidecarMailInboxActDelete)
                )
            }
        }
    }

    private func delete(_ screen: InboxEditScreen) -> KitAction {
        let label = sidecarText("burner_inbox_delete")
        return KitAction(label: label, isDanger: true, isEnabled: !screen.task.isRunning) {
            confirmation = KitConfirmation(
                title: label,
                message: [
                    sidecarText("burner_inbox_delete_line", burnerAddress(screen.address)),
                    screen.isOnly ? sidecarText("burner_inbox_delete_only") : nil,
                ].compactMap { $0 }.joined(separator: " "),
                action: KitAction(label: label, isDanger: true) { controller?.delete(screen.address) }
            )
        }
    }

    /// What the last Save or Delete came to.
    private var said: String? {
        guard let screen else { return nil }
        let failed = sidecarText("burner_inbox_settings_failed")
        return screen.act == SdkSidecarMailInboxActDelete
            ? screen.task.words(unknown: sidecarText("burner_category_write_unknown")) { _ in
                sidecarText("burner_unavailable")
            }
            : screen.task.words(unknown: failed) { _ in failed }
    }
}
