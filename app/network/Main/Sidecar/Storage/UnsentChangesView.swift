//
//  UnsentChangesView.swift
//  URnetwork
//
//  Account > Storage > Changes that aren't in your storage (DESIGN-UI T45, owner
//  decisions 1466 and 1480): each with why, its versions and what the person may
//  do. Nothing is chosen ahead, nothing is done for several at once, and no
//  link, notice or agent leads to a choice.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct UnsentChangesView: View {
    var body: some View {
        SidecarScreen(open: UnsentChangesController.init) { screen, controller in
            UnsentChangesPage(screen: screen ?? UnsentChangesScreen(), controller: controller)
        }
    }
}

private struct UnsentChangesPage: View {
    let screen: UnsentChangesScreen
    let controller: UnsentChangesController?

    @State private var confirmation: KitConfirmation?
    /// the versions that the question is about
    @State private var askedKey = ""
    /// the change whose versions go into the folder that is being chosen
    @State private var savedId = ""
    @State private var isChoosingFolder = false

    private var done: String? { UnsentChangesWords.done(screen.done) }

    var body: some View {
        KitScreen(title: sidecarText("unsent_title")) {
            if screen.shown.body == .content {
                KitPageNote(sidecarText("unsent_intro"))
            }
            if let done {
                KitSection {
                    KitMessage(
                        text: done,
                        action: KitAction(label: sidecarText("dismiss")) { controller?.clearDone() },
                        isInCard: true
                    )
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("unsent_none"), failed: sidecarText("storage_unread")),
                onRetry: { controller?.refresh() }
            ) {
                ForEach(screen.changes) { change in
                    UnsentChangeSection(
                        change: change,
                        controller: controller,
                        onChoose: { choose($0, about: change) },
                        onSave: {
                            savedId = change.id
                            isChoosingFolder = true
                        }
                    )
                }
            }
        }
        .kitConfirmation($confirmation)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { chosen in
            if case .success(let folder) = chosen, let change = screen.changes.first(where: { $0.id == savedId }) {
                controller?.save(change, in: folder)
            }
        }
        .kitOnChange(of: screen.changes.filter(\.isFree).map(\.shownKey)) { shown in
            // it was settled, changed again, or is being saved: the person
            // looks once more
            if confirmation != nil, !shown.contains(askedKey) {
                confirmation = nil
            }
        }
        .kitOnChange(of: done) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    /// The choice is about the versions as they stand here now: the sdk does
    /// nothing where the file changed since.
    private func choose(_ choice: UnsentChoice, about change: UnsentChangesScreen.Change) {
        guard change.isFree else { return }
        guard let question = choice.question else {
            controller?.settle(change, choice.id)
            return
        }
        askedKey = change.shownKey
        confirmation = KitConfirmation(
            title: question.title,
            message: question.message,
            action: KitAction(label: choice.label, isDanger: choice.isDanger) {
                controller?.settle(change, choice.id)
            }
        )
    }
}

private struct UnsentChangeSection: View {
    let change: UnsentChangesScreen.Change
    let controller: UnsentChangesController?
    let onChoose: (UnsentChoice) -> Void
    let onSave: () -> Void

    private var isIdle: Bool { controller != nil && change.isFree }

    var body: some View {
        KitSection(title: UnsentChangesWords.title(change)) {
            KitGroup {
                KitRow(
                    title: UnsentChangesWords.reason(change),
                    supporting: change.folderPath.isEmpty ? nil : sidecarAddress(change.folderPath),
                    isWhole: true
                )
                if let mine = change.mine {
                    UnsentVersion(version: mine)
                }
                if let theirs = change.theirs {
                    UnsentVersion(version: theirs)
                }
                if let missing = UnsentChangesWords.missing(change) {
                    KitRow(title: missing, isWhole: true)
                }
                if change.canCompare || change.isComparing {
                    KitRow(
                        title: sidecarText("unsent_compare"),
                        end: change.isComparing ? .busy : .none,
                        isEnabled: isIdle && !change.isComparing,
                        isWhole: true,
                        action: { controller?.compare(change) }
                    )
                }
            }
            if let error = UnsentChangesWords.error(change) {
                KitNote(text: error, tone: .danger)
                    .padding(.top, KitSpace.gap(.tight))
                    .onAppear { KitAnnouncement.say(error) }
                    .kitOnChange(of: error) { KitAnnouncement.say($0) }
            }
            if let saved = UnsentChangesWords.saved(change) {
                KitNote(text: saved)
                    .padding(.top, KitSpace.gap(.tight))
                    .onAppear { KitAnnouncement.say(saved) }
            }
            let choices = UnsentChangesWords.choices(change)
            if change.canSave || !choices.isEmpty {
                KitGroup {
                    // sending it again stands first, before the save
                    ForEach(choices.filter(\.isAgain)) { row($0) }
                    if change.canSave {
                        KitRow(
                            title: UnsentChangesWords.save(change),
                            end: change.isSaving ? .busy : .none,
                            isEnabled: isIdle,
                            isWhole: true,
                            action: onSave
                        )
                    }
                    ForEach(choices.filter { !$0.isAgain }) { row($0) }
                }
                .padding(.top, KitSpace.gap(.tight))
            }
        }
    }

    private func row(_ choice: UnsentChoice) -> some View {
        KitRow(
            title: choice.label,
            supporting: choice.note,
            end: change.takingId == choice.id ? .busy : .none,
            isEnabled: isIdle,
            isWhole: true,
            isDanger: choice.isDanger,
            action: { onChoose(choice) }
        )
    }
}

/// Whose it is and when, and what it says once the person asked for that.
private struct UnsentVersion: View {
    let version: UnsentChangesScreen.Version

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: UnsentChangesWords.version(version),
                supporting: UnsentChangesWords.unshown(version),
                isWhole: true
            )
            if version.textStateId == SdkSidecarStorageConflictTextShown {
                KitCode(text: version.text, isWords: true)
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.bottom, KitSpace.s)
            }
        }
    }
}
