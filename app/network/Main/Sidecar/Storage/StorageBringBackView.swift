//
//  StorageBringBackView.swift
//  URnetwork
//
//  Account > Storage > Bring files back (DESIGN-UI ST5): an export or a takeout
//  is looked at beside the storage in use, and what the person ticks comes in.
//  Nothing is overwritten, and nothing that was deleted for good is ticked for
//  them.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct StorageBringBackView: View {
    var body: some View {
        SidecarScreen(open: StorageBringBackController.init) { screen, controller in
            StorageBringBackPage(screen: screen ?? StorageBringBackScreen(), controller: controller)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct StorageBringBackPage: View {
    @Environment(\.sidecarEnter) private var enter

    let screen: StorageBringBackScreen
    let controller: StorageBringBackController?

    @State private var isChoosing = false
    /// the picker couldn't give the folder
    @State private var isUnpicked = false

    private var error: String? {
        isUnpicked
            ? sidecarText("storage_back_error_folder") : StorageBringBackWords.error(screen.errorId)
    }

    private var isChoice: Bool { screen.stateId == SdkSidecarStorageBringBackChoose }

    var body: some View {
        let unread = sidecarText("storage_unread")
        KitScreen(
            title: sidecarText("storage_back_title"), menu: menu, primary: primary,
            isBusy: screen.actId == SdkSidecarStorageBringBackActDone
        ) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitPageNote(sidecarText("storage_back_about"))
            KitRead(
                shown: screen.shown,
                words: .page(empty: unread, failed: unread),
                onRetry: { controller?.refresh() }
            ) {
                content
            }
        }
        .kitFoot(isShown: isChoice) { bring }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: StorageBringBackWords.kinds) { chosen in
            switch chosen {
            case .success(let folder):
                isUnpicked = false
                controller?.check(folder)
            case .failure:
                isUnpicked = true
            }
        }
        .keepsAwake(
            .restore, screen.stateId == SdkSidecarStorageBringBackBringing && screen.progress.waitsId.isEmpty
        )
        .kitOnChange(of: screen.stateId) { _ in
            if let line = StorageBringBackWords.line(screen) { KitAnnouncement.say(line) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch screen.stateId {
        case SdkSidecarStorageBringBackPick:
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("storage_back_pick"), isEnabled: screen.can.pick) {
                        isChoosing = true
                    },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: screen.actId == SdkSidecarStorageBringBackActCheck
                )
                if screen.can.pickCopy {
                    KitButton(
                        action: KitAction(label: sidecarText("storage_back_copy")) {
                            isUnpicked = false
                            controller?.checkCopy()
                        },
                        isFullWidth: true
                    )
                }
                if let error { EntryError(text: error) }
            }
        case SdkSidecarStorageBringBackChecking, SdkSidecarStorageBringBackComparing,
             SdkSidecarStorageBringBackBringing:
            KitSection {
                StorageBroughtBar(
                    progress: screen.progress, holderName: screen.holderName, activity: StorageBringBackWords.line(screen) ?? ""
                )
            }
            if screen.can.cancel || screen.actId == SdkSidecarStorageBringBackActCancel {
                KitSection {
                    KitButton(
                        action: KitAction(label: String(localized: "Cancel"), isEnabled: screen.can.cancel) {
                            controller?.cancel()
                        },
                        isBusy: screen.actId == SdkSidecarStorageBringBackActCancel
                    )
                }
            }
        case SdkSidecarStorageBringBackWords:
            made
            KitPageNote(sidecarText("storage_back_words"))
            KitSection {
                RestoreWords(
                    label: String(localized: "Continue"), error: error, isEnabled: screen.can.open,
                    isBusy: screen.actId == SdkSidecarStorageBringBackActOpen,
                    use: { controller?.open(words: $0) ?? false }
                )
            }
        case SdkSidecarStorageBringBackChoose:
            made
            KitPageNote(unknown)
            if screen.leftOutCount != 0 {
                KitSection {
                    StorageLeftOut()
                }
            }
            rows
        case SdkSidecarStorageBringBackDone:
            KitPageNote(sidecarText("storage_back_done"))
            KitPageNote(unknown)
            StorageBroughtStays(stays: screen.stays)
        case SdkSidecarStorageBringBackRestore:
            KitPageNote(sidecarText("storage_back_restore"))
            if let enter {
                KitSection {
                    KitButton(action: KitAction(label: sidecarText("storage_restore")) { enter(.restore) })
                }
            }
        default:
            KitPageNote(StorageBringBackWords.line(screen))
        }
    }

    private var made: some View {
        KitPageNote(StorageBringBackWords.made(screen))
    }

    private var unknown: String? {
        screen.unknownCount == 0 ? nil : sidecarText("storage_back_unknown", screen.unknownCount)
    }

    private var rows: some View {
        let isIdle = controller != nil && screen.actId.isEmpty
        return KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_all"),
                    end: .choice(isChosen: screen.isAllChosen),
                    isEnabled: isIdle && screen.rows.contains { $0.canChoose },
                    action: { controller?.chooseAll(!screen.isAllChosen) }
                )
            }
            KitRows(rows: screen.rows) { row in
                KitRow(
                    title: StorageBroughtWords.title(row.name, kindId: row.kindId, count: row.count),
                    supporting: StorageBringBackWords.row(row),
                    end: screen.actId == SdkSidecarStorageBringBackActChoose && screen.actKey == row.id
                        ? .busy : row.canChoose ? .choice(isChosen: row.isChosen) : .none,
                    isEnabled: row.canChoose && isIdle,
                    isWhole: true,
                    action: { controller?.choose(row, !row.isChosen) }
                )
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }

    private var bring: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if !screen.hasRoom, 0 <= screen.freeByteCount {
                EntryError(text: StorageBringBackWords.room(screen))
            }
            if let error { EntryError(text: error) }
            KitButton(
                action: Press.bringBack(screen, acts: controller),
                weight: .primary,
                isFullWidth: true,
                isBusy: screen.actId == SdkSidecarStorageBringBackActBring
            )
        }
    }

    /// What came in stays, and the picked files aren't touched.
    private var menu: [KitAction] {
        screen.can.giveUp
            ? [KitAction(label: sidecarText("storage_back_let_go")) { controller?.giveUp() }]
            : []
    }

    private var primary: KitAction? {
        guard screen.stateId == SdkSidecarStorageBringBackDone else { return nil }
        return KitAction(label: String(localized: "Done"), isEnabled: screen.can.finish) { controller?.done() }
    }
}

enum StorageBringBackWords {
    /// What can be picked: a folder, or the one file of a takeout or an export.
    static var kinds: [UTType] { [.folder, .zip] + [UTType(filenameExtension: "tar")].compactMap { $0 } }


    /// What the state says; nil for one that its buttons say.
    static func line(_ screen: StorageBringBackScreen) -> String? {
        switch screen.stateId {
        case SdkSidecarStorageBringBackChecking: return sidecarText("storage_back_checking")
        case SdkSidecarStorageBringBackComparing: return sidecarText("storage_back_comparing")
        case SdkSidecarStorageBringBackWords: return sidecarText("storage_back_words")
        case SdkSidecarStorageBringBackLetIn:
            return screen.admitsAt.map { sidecarText("storage_back_let_in", day($0)) }
        case SdkSidecarStorageBringBackBringing: return sidecarText("storage_back_bringing")
        case SdkSidecarStorageBringBackDone: return sidecarText("storage_back_done")
        case SdkSidecarStorageBringBackBusy: return sidecarText("storage_back_busy")
        case SdkSidecarStorageBringBackRestore: return sidecarText("storage_back_restore")
        default: return nil
        }
    }

    /// When it was made and on which device; nil where it doesn't say.
    static func made(_ screen: StorageBringBackScreen) -> String? {
        screen.madeAt.map {
            screen.deviceName.isEmpty
                ? sidecarText("storage_back_made", day($0))
                : sidecarText("storage_back_made_on", day($0), sidecarName(screen.deviceName))
        }
    }

    /// How a row stands against the storage, and what it will be called.
    static func row(_ row: StorageBringBackScreen.Row) -> String? {
        // said before anything is chosen; the other reasons are for the end
        let isSaid = [SdkSidecarStorageStaysNewReaders, SdkSidecarStorageStaysGit, SdkSidecarStorageStaysGitFile].contains(row.stayedId)
        return KitRules.facts([
            state(row), row.asName.isEmpty ? nil : sidecarText("storage_back_as", sidecarName(row.asName)),
            isSaid ? StorageBroughtWords.stays(row.stayedId) : nil,
        ])
    }

    private static func state(_ row: StorageBringBackScreen.Row) -> String? {
        switch row.stateId {
        case SdkSidecarStorageBringBackMissing: return sidecarText("storage_back_missing")
        case SdkSidecarStorageBringBackDiffers: return sidecarText("storage_back_differs", row.count)
        case SdkSidecarStorageBringBackErased: return sidecarText("storage_back_erased")
        case SdkSidecarStorageBringBackSame: return sidecarText("storage_back_same")
        case SdkSidecarStorageBringBackClosed: return sidecarText("storage_back_closed")
        default: return nil
        }
    }

    static func room(_ screen: StorageBringBackScreen) -> String {
        sidecarText("storage_back_room", sidecarSize(screen.chosenByteCount), sidecarSize(screen.freeByteCount))
    }

    /// Why the last step did nothing; nil for none. Anything that this build
    /// doesn't know can be tried again.
    static func error(_ id: String) -> String? {
        switch id {
        case SdkSidecarStorageBringBackErrorNone: return nil
        case SdkSidecarStorageBringBackErrorFiles: return sidecarText("storage_back_error_files")
        case SdkSidecarStorageBringBackErrorFolder: return sidecarText("storage_back_error_folder")
        case SdkSidecarStorageBringBackErrorNetwork: return sidecarText("storage_back_error_network")
        case SdkSidecarStorageBringBackErrorWords: return sidecarText("storage_back_error_words")
        case SdkSidecarStorageBringBackErrorRoom: return sidecarText("storage_back_error_room")
        case SdkSidecarStorageBringBackErrorRoomThere: return sidecarText("storage_back_error_room_there")
        case SdkSidecarStorageBringBackErrorRules: return sidecarText("storage_back_error_rules")
        default: return sidecarText("storage_back_error_retry")
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .long, time: .omitted)
    }
}
