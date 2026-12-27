//
//  GivenFoldersView.swift
//  URnetwork
//
//  Settings › Agents › Folders on this device: the folders of an iPhone or
//  iPad that the person lets their agents use, and whether they may write there.
//

#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct GivenFoldersView: View {
    var body: some View {
        SidecarScreen(open: { GivenFoldersController($0) }) { screen, controller in
            GivenFoldersPage(screen: screen ?? GivenFoldersScreen(), controller: controller)
        }
    }
}

private struct GivenFoldersPage: View {
    @Environment(\.scenePhase) private var scenePhase

    let screen: GivenFoldersScreen
    let controller: GivenFoldersController?

    @State private var isChoosing = false
    /// the folder that is chosen again, "" for a new one
    @State private var again = ""
    @State private var removing: GivenFoldersScreen.Folder?

    var body: some View {
        KitScreen(title: sidecarText("given_folders_title")) {
            KitPageNote(sidecarText("given_folders_hint"))
            if !screen.errorId.isEmpty {
                KitSection {
                    KitMessage(
                        text: sidecarText(
                            screen.errorId == SdkSidecarGivenFoldersMany ? "given_folders_many" : "given_folders_not_saved"
                        ),
                        action: KitAction(label: String(localized: "Got it")) { controller?.dismissError() },
                        isInCard: true
                    )
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("given_folders_none"), failed: sidecarText("given_folders_unread")),
                skeletonCount: 1, onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                ForEach(screen.folders) { folder in
                    KitSection {
                        KitGroup { rows(folder) }
                    }
                }
                KitPageNote(sidecarText("given_folders_write_hint"))
            }
            if screen.shown.body != .skeleton {
                KitSection {
                    KitButton(action: KitAction(
                        label: sidecarText("given_folders_add"), isEnabled: controller != nil && !screen.isBusy
                    ) { choose("") })
                }
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { chosen in
            if case .success(let folder) = chosen {
                controller?.picked(folder, again: again)
            }
        }
        .sidecarSheet(removing, id: \.id, onClose: { removing = nil }) { folder in
            SidecarQuestion(
                title: folder.name,
                message: sidecarText("given_folders_remove_body"),
                confirm: KitAction(
                    label: sidecarText("given_folders_remove"), isDanger: true, isEnabled: controller != nil
                ) {
                    controller?.remove(folder)
                    removing = nil
                },
                onCancel: { removing = nil }
            )
        }
        // a folder may have gone, or come back, while another app was open
        .kitOnChange(of: scenePhase) { phase in
            if phase == .active {
                controller?.refresh()
            }
        }
    }

    private func choose(_ folderId: String) {
        again = folderId
        isChoosing = true
    }

    /// What it is, and under it what agents may do there, or why they can't.
    @ViewBuilder
    private func rows(_ folder: GivenFoldersScreen.Folder) -> some View {
        KitRow(
            title: folder.name,
            supporting: folder.place.isEmpty ? nil : folder.place,
            end: folder.isBusy ? .busy : .menu(
                [KitAction(label: sidecarText("given_folders_remove"), isDanger: true) { removing = folder }],
                label: sidecarText("burner_more")
            ),
            isWhole: true
        )
        switch folder.stateId {
        case SdkSidecarGivenFolderErrorRight:
            problem(folder, "given_folders_right_lost", chooseAgain(folder))
        case SdkSidecarGivenFolderErrorGone:
            problem(folder, "given_folders_gone", chooseAgain(folder))
        case SdkSidecarGivenFolderErrorAway:
            problem(folder, "given_folders_away", KitAction(label: String(localized: "Retry")) { controller?.refresh() })
        default:
            KitRow(
                title: sidecarText("given_folders_write"),
                end: .toggle(isOn: folder.canWrite) { controller?.setCanWrite(folder, $0) },
                isEnabled: controller != nil && !folder.isBusy
            )
        }
    }

    private func chooseAgain(_ folder: GivenFoldersScreen.Folder) -> KitAction {
        KitAction(label: sidecarText("given_folders_choose_again")) { choose(folder.id) }
    }

    private func problem(_ folder: GivenFoldersScreen.Folder, _ textId: String, _ action: KitAction) -> some View {
        KitRow(
            title: sidecarText(textId), end: .act(action), isEnabled: controller != nil && !folder.isBusy, isWhole: true
        )
    }
}
#endif
