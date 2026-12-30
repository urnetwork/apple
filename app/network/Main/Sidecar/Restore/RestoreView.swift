//
//  RestoreView.swift
//  URnetwork
//
//  "Restore from an export": the folder is picked and looked at, the 12 words
//  restore it, and once the network's wait is over they are entered again.
//

import SwiftUI
import URnetworkSdk

/// The way here, on the set-up page of a device that may still restore.
struct RestoreOffer: View {
    @Environment(\.sidecarEnter) private var enter

    var body: some View {
        SidecarScreen(isPart: true, on: .opened(RestoreController.init)) { screen, _ in
            // always there: a part without a view never appears
            VStack(alignment: .leading, spacing: 0) {
                if let enter, screen?.isOffered == true {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarText("storage_restore"),
                                supporting: sidecarText("storage_restore_about_app"),
                                end: .go(),
                                action: { enter(.restore) }
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RestoreView: View {
    /// to the set-up page, while nothing has begun
    let back: () -> Void
    /// leaves the page. A restore goes on
    let close: () -> Void

    /// the export that the person picked last. The system may close the sidecar
    /// while they look for their 12 words elsewhere, and what was checked goes
    /// with it: the page that is back checks it again
    @State private var folder: URL?

    var body: some View {
        SidecarScreen(pageId: "", on: .opened(RestoreController.init)) { screen, controller in
            RestorePage(screen: screen, controller: controller, back: back, close: close, folder: $folder)
                // what was typed is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct RestorePage: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarEnter) private var enter

    let screen: RestoreScreen?
    let controller: RestoreController?
    let back: () -> Void
    let close: () -> Void
    @Binding var folder: URL?

    @State private var isChoosing = false
    /// this controller was given the folder already
    @State private var hasChecked = false
    /// the picker couldn't give the folder
    @State private var isUnpicked = false
    /// the export of which the person said that no other device is left
    @State private var aloneFor: RestoreScreen.Export?
    @State private var confirmation: KitConfirmation?

    var body: some View {
        page
            .kitPage(title: sidecarText("storage_restore"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // the set-up can't be reached while a restore has begun
                    if screen?.hasBegun == false {
                        Button("Back", action: back)
                    } else {
                        Button("Close", action: close)
                    }
                }
            }
            .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { chosen in
                switch chosen {
                case .success(let picked):
                    isUnpicked = false
                    folder = picked
                    check(picked)
                case .failure:
                    isUnpicked = true
                }
            }
            .kitConfirmation($confirmation)
            .storageOtherHolderQuestion(
                screen?.otherHolder,
                keep: { controller?.keepOtherHolder() },
                confirm: { controller?.confirmHolderLost($0) }
            )
            .keepsAwake(.restore, screen?.isBusy == true)
            // what it asked has changed
            .kitOnChange(of: screen?.canGiveUp) { _ in confirmation = nil }
            .onChange(of: line) { line in
                if let line {
                    KitAnnouncement.say(line)
                }
            }
            .onAppear {
                leaveOnceOver(screen?.isOver)
                checkAgain(screen?.takesExport)
            }
            .onChange(of: screen?.isOver) { leaveOnceOver($0) }
            .onChange(of: screen?.takesExport) { checkAgain($0) }
    }

    @ViewBuilder
    private var page: some View {
        if screen == nil, host.opened == nil {
            SidecarHostStateView()
        } else {
            let shown = screen?.shown ?? .loading
            KitColumn {
                KitRead(
                    shown: shown,
                    words: KitReadWords(
                        empty: "", failed: String(localized: "Couldn't load. Check your connection and try again.")
                    ),
                    skeletonCount: 2,
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        content(screen)
                    }
                }
                .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
            }
        }
    }

    @ViewBuilder
    private func content(_ screen: RestoreScreen) -> some View {
        switch screen.step {
        case .pick:
            pick(screen)
        case .working(let progress, let count, let line):
            KitSection {
                KitProgressLines(
                    progress: progress, dot: .working, words: count.isEmpty ? line : count,
                    activity: count.isEmpty ? nil : line
                )
            }
            KitPageNote(screen.isRestoring ? sidecarText("storage_restore_open_app") : nil)
            if screen.canCancel {
                KitSection {
                    KitButton(action: KitAction(label: String(localized: "Cancel")) {
                        folder = nil
                        controller?.cancel()
                    })
                }
            }
        case .offer(let export):
            offer(export, screen)
        case .words(let line):
            KitSection { KitPlainText(text: line) }
            KitSection {
                RestoreWords(
                    label: String(localized: "Continue"), error: screen.error, isEnabled: true, isBusy: screen.isGoingOn,
                    use: { controller?.goOn(words: $0) ?? false }
                )
            }
        case .waiting(let wait):
            KitSection(title: sidecarText("storage_restore_waiting")) { wait.line.map { KitPlainText(text: $0) } }
            KitSection { KitPlainText(text: sidecarText("storage_restore_meanwhile")) }
            KitPageNote(sidecarText("storage_restore_mail"))
        case .newCode:
            KitSection { KitPlainText(text: sidecarText("storage_restore_new_code")) }
            if let enter {
                KitSection {
                    KitButton(
                        action: KitAction(label: sidecarText("recovery_code_create_new")) { enter(.setUp) },
                        weight: .primary,
                        isFullWidth: true
                    )
                }
            }
        }
    }

    // MARK: the export

    @ViewBuilder
    private func pick(_ screen: RestoreScreen) -> some View {
        let isStopped = screen.stateId == SdkSidecarStorageRestoreStopped
        KitSection {
            KitPlainText(text: sidecarText(isStopped ? "storage_restore_stopped" : "storage_restore_about_app"))
        }
        if isStopped, let madeAt = screen.stoppedExportAt {
            KitPageNote(sidecarText("storage_restore_stopped_made", Self.day(madeAt)))
        }
        if let error = isUnpicked ? RestoreScreen.words(SdkSidecarStorageRestoreErrorRetry) : screen.error {
            EntryError(text: error)
                .padding(.top, KitSpace.gap(.block))
        }
        KitSection {
            KitButton(
                action: KitAction(
                    label: sidecarText("storage_restore_folder"), isEnabled: controller != nil && screen.takesExport
                ) { isChoosing = true },
                weight: .primary,
                isFullWidth: true
            )
        }
        giveUpButton(screen)
    }

    @ViewBuilder
    private func giveUpButton(_ screen: RestoreScreen) -> some View {
        if screen.canGiveUp {
            KitSection {
                KitButton(action: giveUp(screen), weight: .text)
            }
        }
    }

    private var otherFolder: some View {
        KitSection {
            KitButton(action: KitAction(label: sidecarText("storage_restore_folder")) { isChoosing = true })
        }
    }

    /// The export itself isn't touched, and the question says how much goes.
    private func giveUp(_ screen: RestoreScreen) -> KitAction {
        KitAction(label: sidecarText("storage_restore_give_up"), isDanger: true) {
            confirmation = KitConfirmation(
                title: sidecarText("storage_restore_give_up_title"),
                message: sidecarText("storage_restore_give_up_body", sidecarSize(screen.stoppedByteCount)),
                action: KitAction(label: sidecarText("storage_restore_give_up"), isDanger: true) { controller?.giveUp() }
            )
        }
    }

    /// What the export says of itself, what restoring it costs, and the person's
    /// word that no other device is left.
    @ViewBuilder
    private func offer(_ export: RestoreScreen.Export, _ screen: RestoreScreen) -> some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let madeAt = export.madeAt {
                    KitPlainText(text: sidecarText("storage_restore_made", Self.day(madeAt)))
                    KitPlainText(text: sidecarText("storage_restore_erased"))
                } else {
                    KitPlainText(text: sidecarText("storage_import_erased"))
                }
            }
        }
        KitSection(title: sidecarText("storage_restore_devices")) {
            KitGroup {
                ForEach(export.devices) { device in
                    KitRow(
                        title: device.id,
                        supporting: device.admittedAt.map { sidecarText("storage_restore_device", Self.day($0)) },
                        isWhole: true
                    )
                }
            }
        }
        if !export.refusalId.isEmpty {
            EntryError(text: RestoreScreen.words(export.refusalId))
                .padding(.top, KitSpace.gap(.block))
            KitPageNote(export.room)
            otherFolder
        } else {
            let isAlone = export.isSame(as: aloneFor)
            KitSection { KitPlainText(text: sidecarText("storage_restore_other_device_app")) }
            if let dates = export.wait.line {
                KitSection { KitPlainText(text: dates) }
                KitSection { KitPlainText(text: sidecarText("storage_restore_meanwhile")) }
            }
            KitSection { KitPlainText(text: sidecarText("storage_restore_mail")) }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("storage_restore_none_left"),
                        end: .toggle(isOn: isAlone) { aloneFor = $0 ? export : nil }
                    )
                }
            }
            KitPageNote(export.signOut)
            KitSection {
                RestoreWords(
                    label: sidecarText("storage_restore"), error: screen.error, isEnabled: isAlone, isBusy: false,
                    use: { controller?.restore(words: $0) ?? false }
                )
            }
            // the one that stopped here may be of another export
            if screen.canGiveUp {
                otherFolder
            }
        }
        giveUpButton(screen)
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .long, time: .omitted)
    }

    // MARK: what is read out, and the end

    private var line: String? {
        switch screen?.step {
        case .working(_, _, let line), .words(let line):
            return line
        case .waiting(let wait):
            return wait.line
        case .newCode:
            return sidecarText("storage_restore_new_code")
        default:
            return nil
        }
    }

    private func check(_ folder: URL) {
        guard let controller else { return }
        hasChecked = true
        controller.check(folder)
    }

    /// Once for a controller that opened after the folder was picked.
    private func checkAgain(_ takesExport: Bool?) {
        guard takesExport == true, !hasChecked, screen?.export == nil, screen?.error == nil, let folder else { return }
        check(folder)
    }

    private func leaveOnceOver(_ isOver: Bool?) {
        if isOver == true {
            close()
        }
    }
}

/// The field for the 12 words. A secret: this field alone has them, and they go
/// once they were used. A typing mistake stays to be corrected.
struct RestoreWords: View {
    let label: String
    let error: String?
    let isEnabled: Bool
    let isBusy: Bool
    /// false where they are no recovery code, which changed nothing
    let use: (String) -> Bool

    @State private var words = ""
    @State private var useCount = 0
    @State private var isNoCode = false

    var body: some View {
        EntryForm(
            field: EntryField(
                label: sidecarText("storage_restore_enter"), text: $words, isEnabled: isEnabled && !isBusy,
                useCount: useCount
            ),
            error: isNoCode ? sidecarText("storage_restore_words_wrong") : error,
            isBusy: isBusy,
            act: KitAction(label: label) {
                isNoCode = !use(words)
                if !isNoCode {
                    words = ""
                    useCount += 1
                }
            }
        )
        .onChange(of: words) { words in
            if !words.isEmpty {
                isNoCode = false
            }
        }
    }
}
