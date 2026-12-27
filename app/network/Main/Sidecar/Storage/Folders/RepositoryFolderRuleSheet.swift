//
//  RepositoryFolderRuleSheet.swift
//  URnetwork
//
//  Making a rule for folders, or changing one: whom it is about, and where they
//  may change files. What the rule doesn't do stands over the button.
//

import SwiftUI
import URnetworkSdk

struct RepositoryFolderRuleSheet: View {
    let sheet: RepositoryFoldersScreen.Sheet
    let controller: RepositoryFoldersController?

    @State private var query = ""
    @State private var typed = ""
    /// a new one empties the field
    @State private var fieldId = 0
    /// what was typed is on its way into the list
    @State private var isAdding = false

    private var isIdle: Bool { controller != nil && !sheet.isSending }
    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let heading = sheet.isNew ? sidecarText("repo_folders_start") : sidecarText("repo_folders_edit")
        // Save waits until the sentences at the end were on the screen
        KitSheet(heading: heading, request: AnyHashable(sheet.noteIds)) {
            who
            folders
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    ForEach(sheet.noteIds.compactMap(RepositoryFoldersWords.note), id: \.self) { KitPlainNote(text: $0) }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if !sheet.errorId.isEmpty {
                    KitNote(text: RepositoryFoldersWords.error(sheet.errorId), tone: .danger)
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeSheet() },
                    primary: KitAction(
                        label: String(localized: "Save"), isEnabled: isIdle && sheet.canSave, needsAll: true
                    ) { controller?.save(sheet) },
                    isBusy: sheet.isSending
                )
            }
        }
        .interactiveDismissDisabled(sheet.isSending)
        .kitOnChange(of: sheet.errorId) { errorId in
            if !errorId.isEmpty { KitAnnouncement.say(RepositoryFoldersWords.error(errorId)) }
        }
        .kitOnChange(of: sheet.pathErrorId) { errorId in
            if let words = RepositoryFoldersWords.pathError(errorId) { KitAnnouncement.say(words) }
        }
        .kitOnChange(of: sheet.folders) { _ in
            // the list has what was typed
            if isAdding, sheet.pathErrorId.isEmpty {
                isAdding = false
                typed = ""
                fieldId += 1
            }
        }
    }

    @ViewBuilder
    private var who: some View {
        KitSection(title: sidecarText("repo_folders_who")) {
            if let who = sheet.who {
                KitGroup {
                    KitRow(
                        title: RepositoryFoldersWords.name(who), supporting: RepositoryFoldersWords.facts(who),
                        // a rule that stands is about the same ones for good
                        end: sheet.isNew ? .go() : .none, isEnabled: isIdle, isWhole: true,
                        action: sheet.isNew ? { controller?.setWho(nil, in: sheet) } : nil
                    )
                }
                .privacySensitive()
            } else {
                KitSearch(text: $query, label: sidecarText("repo_folders_who_search"))
                    .padding(.bottom, KitSpace.gap(.tight))
                    .onChange(of: query) { controller?.searchWho($0, in: sheet) }
                KitRows(rows: sheet.choices) { choice in
                    KitRow(
                        title: RepositoryFoldersWords.name(choice), supporting: RepositoryFoldersWords.facts(choice),
                        isEnabled: isIdle, isWhole: true, action: { controller?.setWho(choice, in: sheet) }
                    )
                    .privacySensitive()
                }
                if sheet.hasMoreChoices {
                    KitButton(
                        action: KitAction(label: sidecarText("bot_run_show_more"), isEnabled: isIdle) {
                            controller?.loadMoreChoices(in: sheet)
                        },
                        weight: .text
                    )
                }
            }
        }
    }

    private struct Folder: Identifiable {
        let id: String
    }

    private var folders: some View {
        KitSection(title: sidecarText("repo_folders_may_change")) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if !sheet.folders.isEmpty {
                    VStack(spacing: 0) {
                        KitRows(rows: sheet.folders.map(Folder.init)) { folder in
                            KitRow(
                                title: sidecarAddress(folder.id),
                                end: .act(KitAction(label: String(localized: "Remove"), isEnabled: isIdle) {
                                    controller?.remove(folder.id, in: sheet)
                                }),
                                isWhole: true
                            )
                            .privacySensitive()
                        }
                    }
                }
                BotFormField(
                    label: sidecarText("repo_folders_add_folder"), value: typed, kind: .name,
                    note: RepositoryFoldersWords.pathError(sheet.pathErrorId), hint: sidecarText("repo_folders_folder_hint"),
                    isEnabled: isIdle
                ) { typed = $0 }
                .id(fieldId)
                .onSubmit(add)
                KitButton(action: KitAction(
                    label: sidecarText("repo_folders_add_folder"), isEnabled: isIdle && !trimmed.isEmpty, run: add
                ))
                if let browse = sheet.browse {
                    RepositoryFolderBrowse(
                        browse: browse, isEnabled: isIdle, onAdd: {
                            isAdding = false
                            controller?.add($0, in: sheet)
                        },
                        onOpen: { controller?.browse(to: $0, in: sheet) }
                    )
                }
            }
        }
    }

    private func add() {
        guard isIdle, !trimmed.isEmpty else { return }
        isAdding = true
        controller?.add(trimmed, in: sheet)
    }
}
