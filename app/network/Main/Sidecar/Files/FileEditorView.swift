//
//  FileEditorView.swift
//  URnetwork
//
//  A file over the page that names it: which one it is where that is not
//  clear (DESIGN-UI T46), its text (T44), and both texts where somebody
//  changed it too (T45). Back keeps what isn't saved as a draft. No tool call,
//  event or answer opens one: only the person does.
//

import SwiftUI
import URnetworkSdk

struct FileEditorView: View {
    let target: FileEditorTarget
    /// the file was left
    let onClose: () -> Void
    /// the build of the Go app that the file is of, once the file was left; nil
    /// where nothing leads to one
    var onBuild: ((_ path: String) -> Void)?
    /// a mail that a file was found by, nil where none can be opened
    var onMail: ((_ messageId: String) -> Void)?

    @StateObject private var picker = FileEditorPicker()

    var body: some View {
        SidecarScreen(open: { [picker] in FileEditorController($0, target: target, picker: picker) }) { screen, controller in
            FileEditorPage(screen: screen, controller: controller, onClose: onClose, onBuild: onBuild, onMail: onMail)
        }
        .fileEditorPicker(picker)
        .onAppear { picker.isShown = true }
        .onDisappear { picker.isShown = false }
    }
}

private struct FileEditorPage: View {
    /// the file whose build comes in its place, "" for none
    @State private var buildPath = ""

    let screen: FileEditorScreen?
    let controller: FileEditorController?
    let onClose: () -> Void
    let onBuild: ((_ path: String) -> Void)?
    let onMail: ((_ messageId: String) -> Void)?

    var body: some View {
        page
            // Back asks the controller, which keeps the draft first
            .navigationBarBackButtonHidden(controller != nil)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    if let controller {
                        Button {
                            buildPath = ""
                            // a page that never got its file has nothing to keep
                            if screen == nil {
                                onClose()
                            } else {
                                controller.leave()
                            }
                        } label: {
                            Label("Back", systemImage: "chevron.backward")
                        }
                    }
                }
            }
            .onChange(of: screen?.isClosed ?? false) { isClosed in
                guard isClosed else { return }
                if let onBuild, !buildPath.isEmpty {
                    onBuild(buildPath)
                } else {
                    onClose()
                }
            }
    }

    @ViewBuilder
    private var page: some View {
        if let screen, let file = screen.file {
            if let conflict = screen.conflict {
                FileConflictPage(screen: screen, file: file, conflict: conflict, controller: controller)
            } else if let text = screen.text ?? screen.document.map({ _ in FileEditorScreen.Text.empty }) {
                // a picture, or a file from Word, has no text of its own
                FileTextPage(screen: screen, file: file, text: text, controller: controller, onBuild: build(file))
                    .id(file.path)
            }
        } else {
            FileChoicePage(screen: screen ?? FileEditorScreen(), controller: controller, onMail: onMail)
        }
    }
}

extension FileEditorPage {
    /// Leaves the file for its build, nil for a file that has none.
    private func build(_ file: FileEditorScreen.File) -> (() -> Void)? {
        guard onBuild != nil, screen?.canBuildGoApp == true else { return nil }
        return {
            buildPath = file.path
            controller?.leave()
        }
    }
}

// MARK: T44

/// The text, with one quiet line for where it stands.
private struct FileTextPage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var typing = FileEditorTyping()
    @State private var isFinding = false
    @State private var asked: KitConfirmation?

    let screen: FileEditorScreen
    let file: FileEditorScreen.File
    let text: FileEditorScreen.Text
    let controller: FileEditorController?
    /// nil for a file that has no build
    let onBuild: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            // what was not done says that the changes are kept too
            KitNote(text: FileEditorWords.problem(screen) ?? FileEditorWords.stands(screen, file))
            if let document = screen.document, document.canShowSource, let controller {
                FileSourceSwitch(isText: document.isText, desk: controller.desk) { typing.flush() }
            }
            if let document = screen.document, !document.isText, let controller {
                FileDocumentPage(desk: controller.desk, screen: screen, file: file, document: document)
            } else {
                FileEditorField(
                    text: text, isEditable: screen.isEditable, match: FileEditorMatch(screen), label: file.name,
                    typing: typing
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if isFinding {
                FileFindRow(screen: screen, controller: controller)
            }
            #if os(iOS)
            tools
                .frame(maxWidth: .infinity, alignment: .trailing)
            #endif
        }
        .padding(.horizontal, KitSpace.edge)
        .kitPage(title: file.name, action: file.readOnly.isEmpty ? save : nil, menu: menu)
        #if os(macOS)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) { tools }
        }
        #endif
        .background { shortcuts }
        .kitConfirmation($asked)
        .onAppear { listen(to: controller) }
        .onDisappear { typing.flush() }
    }

    private func listen(to controller: FileEditorController?) {
        typing.send = { [weak controller] in controller?.edit($0, revision: $1, cursor: $2) }
    }

    /// Save of a picture that can't be written in its own kind names the new file.
    private var saveLabel: String {
        if let name = screen.document?.picture?.savesAs, !name.isEmpty { return sidecarText("file_doc_save_as", name) }
        return screen.waiter.isEmpty ? String(localized: "Save") : sidecarText("bot_file_save_now")
    }

    private var save: KitAction {
        KitAction(
            label: saveLabel,
            isEnabled: screen.canSave
        ) {
            typing.flush()
            controller?.save()
        }
    }

    private var menu: [KitAction] {
        var actions: [KitAction] = []
        if let onBuild {
            // what is saved is what is built
            actions.append(KitAction(
                label: sidecarText("go_app_build"), isEnabled: !screen.isDirty && !screen.isBusy
            ) { onBuild() })
        }
        if let document = screen.document, document.canOpenElsewhere, document.showsId != SdkFileDocumentShowsFacts {
            actions.append(KitAction(label: sidecarText("file_doc_elsewhere"), isEnabled: !screen.isBusy) {
                typing.flush()
                controller?.desk.openElsewhere()
            })
        }
        if screen.canExport {
            actions.append(KitAction(label: String(localized: "Share")) {
                askToExport(String(localized: "Share"), as: .share)
            })
            actions.append(KitAction(label: sidecarText("filelink_make")) {
                askToExport(sidecarText("filelink_make"), as: .link)
            })
            actions.append(KitAction(label: sidecarText("bot_file_export")) {
                askToExport(sidecarText("bot_file_export"), as: .copy)
            })
        }
        if screen.canDiscard {
            let label = sidecarText("burner_discard")
            actions.append(KitAction(label: label, isDanger: true) {
                asked = KitConfirmation(
                    title: label, message: sidecarText("bot_file_discard_body"),
                    action: KitAction(label: label, isDanger: true) { controller?.leave(isDiscarded: true) }
                )
            })
        }
        return actions
    }

    /// Said before each copy that leaves: nothing of the sidecar's protects it.
    private func askToExport(_ label: String, as use: FileEditorPicker.Use) {
        asked = KitConfirmation(
            title: label, message: sidecarText("bot_file_warning"),
            action: KitAction(label: label) { controller?.export(as: use) }
        )
    }

    // MARK: the tools, under the thumb or in the window's bar

    private var tools: some View {
        HStack(spacing: 0) {
            tool(sidecarText("burner_undo"), "arrow.uturn.backward", isEnabled: screen.canUndo) { move(isForward: false) }
            tool(sidecarText("bot_file_redo"), "arrow.uturn.forward", isEnabled: screen.canRedo) { move(isForward: true) }
            tool(
                isFinding ? String(localized: "Done") : sidecarText("bot_sessions_search_action"), "magnifyingglass",
                isEnabled: true, run: toggleFind
            )
        }
    }

    private func tool(
        _ label: String, _ systemImage: String, isEnabled: Bool, run: @escaping () -> Void
    ) -> some View {
        Button(action: run) {
            Image(systemName: systemImage)
                .foregroundColor(
                    isEnabled ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
                )
                .frame(width: KitSpace.target, height: KitSpace.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(Text(verbatim: label))
        .help(Text(verbatim: label))
    }

    /// The platform's keys, with or without a button in sight.
    private var shortcuts: some View {
        Group {
            Button("") { move(isForward: false) }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!screen.canUndo)
            Button("") { move(isForward: true) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!screen.canRedo)
            Button("") { save.run() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!screen.canSave)
            Button("", action: toggleFind)
                .keyboardShortcut("f", modifiers: .command)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func move(isForward: Bool) {
        typing.flush()
        if isForward {
            controller?.redo()
        } else {
            controller?.undo()
        }
    }

    private func toggleFind() {
        isFinding.toggle()
        if !isFinding {
            controller?.find("")
        }
    }
}

private struct FileFindRow: View {
    @State private var typed = ""
    @FocusState private var isFocused: Bool

    let screen: FileEditorScreen
    let controller: FileEditorController?

    var body: some View {
        HStack(spacing: KitSpace.s) {
            KitSearch(text: $typed, label: sidecarText("bot_file_find", screen.matchCount))
                .focused($isFocused)
                .onSubmit { next() }
            KitButton(
                action: KitAction(label: String(localized: "Next"), isEnabled: screen.canAdvance, run: next), weight: .text
            )
        }
        .onAppear {
            typed = screen.find
            isFocused = true
        }
        .onChange(of: typed) { controller?.find($0) }
    }

    private func next() {
        if screen.canAdvance {
            controller?.findNext(screen.find)
        }
    }
}

// MARK: T45

/// Who changed it and when, both texts line by line, then what to do with the
/// two.
private struct FileConflictPage: View {
    let screen: FileEditorScreen
    let file: FileEditorScreen.File
    let conflict: FileEditorScreen.Conflict
    let controller: FileEditorController?

    var body: some View {
        KitScreen(
            title: sidecarText("bot_file_conflict"),
            primary: !conflict.canResolve ? nil : KitAction(label: sidecarText("bot_file_resolve"), isEnabled: !screen.isBusy) {
                controller?.save(.resolve)
            },
            isBusy: screen.isBusy
        ) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: file.name,
                        supporting: FileEditorWords.changed(conflict.change),
                        isWhole: true
                    )
                }
            }
            KitPageNote(FileEditorWords.sides)
            if conflict.lines.isEmpty {
                KitPageNote(sidecarText("bot_file_unseen"))
            } else {
                KitSection {
                    KitGroup {
                        BotDiffText(
                            lines: conflict.lines, added: sidecarText("bot_file_theirs"),
                            removed: sidecarText("bot_file_yours")
                        )
                    }
                }
            }
            KitPageNote(FileEditorWords.problem(screen))
            KitSection {
                KitGroup {
                    choice(sidecarText("bot_file_copy"), sidecarText("bot_file_copy_line"), .copy)
                    choice(sidecarText("bot_file_keep"), sidecarText("bot_file_keep_line"), .mine)
                    choice(sidecarText("bot_file_take"), sidecarText("bot_file_take_line"), .theirs)
                }
            }
        }
    }

    /// Each says what it does to the other text.
    private func choice(_ title: String, _ line: String, _ choice: FileEditorController.Choice) -> some View {
        KitRow(title: title, supporting: line, end: .go(), isEnabled: !screen.isBusy, isWhole: true) {
            controller?.save(choice)
        }
    }
}

// MARK: T46

/// The few files it may be, each with why, or all their names by the place
/// they are in. What only a deleted mail names is folded away under them.
private struct FileChoicePage: View {
    @State private var typed = ""
    @State private var isTyped = false
    @State private var isDeletedShown = false
    @State private var asked: KitConfirmation?

    let screen: FileEditorScreen
    let controller: FileEditorController?
    let onMail: ((_ messageId: String) -> Void)?

    private var shownWords: String {
        isTyped ? typed : screen.words.isEmpty ? screen.path : screen.words
    }

    var body: some View {
        KitScreen(title: sidecarText("bot_file_which")) {
            KitSection {
                KitSearch(
                    text: Binding(
                        get: { shownWords },
                        set: { words in
                            let isChanged = words != shownWords
                            typed = words
                            isTyped = true
                            if isChanged, !words.allSatisfy(\.isWhitespace) {
                                controller?.type(words)
                            }
                        }
                    ),
                    label: sidecarText("bot_sessions_search_action")
                )
                .onSubmit {
                    let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if isTyped, screen.canSearch, !words.isEmpty {
                        controller?.search(words, isNamesOnly: screen.isNamesOnly)
                    }
                }
            }
            if let problem = FileEditorWords.problem(screen) {
                KitSection {
                    KitMessage(
                        text: problem,
                        action: KitAction(label: String(localized: "Retry"), isEnabled: !screen.isBusy) {
                            controller?.search("", isNamesOnly: screen.isNamesOnly)
                        }
                    )
                }
            }
            // where was not looked, before what was found elsewhere
            ForEach(screen.coverage.filter { $0 != screen.awayLine }, id: \.self) { KitPageNote($0) }
            // the repositories whose names this device had no room for: they are
            // fetched when the person asks
            if 0 < screen.awayCount {
                KitMessage(
                    text: sidecarText("bot_file_repos_away_device", screen.awayCount),
                    action: KitAction(label: sidecarText("bot_file_search_more"), isEnabled: screen.canSearchMore) {
                        controller?.searchMore()
                    },
                    isInCard: true
                )
            }
            if (screen.cards ?? []).isEmpty, screen.isBusy || screen.isReading || controller == nil {
                KitSkeleton(count: 3)
            } else if let cards = screen.cards {
                found(cards)
            }
            if 0 < screen.moreCount {
                KitButton(
                    action: KitAction(
                        label: sidecarText(
                            "bot_sessions_group_count", sidecarText("bot_run_show_more"), screen.moreCount
                        ),
                        isEnabled: screen.canSearch
                    ) { controller?.search("", isNamesOnly: true) },
                    weight: .text
                )
            }
            if 0 < screen.deletedCount {
                KitFold(title: sidecarText("bot_file_deleted_mail", screen.deletedCount), isOpen: $isDeletedShown) {
                    each(screen.deletedCards)
                }
            }
        }
        .kitConfirmation($asked)
        .kitOnChange(of: screen.words) { _ in isDeletedShown = false }
    }

    @ViewBuilder
    private func found(_ cards: [FileEditorCard]) -> some View {
        if cards.isEmpty {
            // one that only a deleted mail names is said under it
            KitPageNote(screen.deletedCount == 0 ? FileEditorWords.none(screen) : nil)
        } else if screen.isNamesOnly {
            ForEach(FileEditorWords.places(cards), id: \.place) { place in
                KitSection(title: place.place.isEmpty ? nil : place.place) {
                    KitRows(rows: place.cards) { card in
                        KitRow(
                            title: card.name, supporting: sidecarAddress(card.path), end: .go(),
                            isEnabled: !screen.isBusy
                        ) { controller?.choose(card) }
                    }
                }
            }
        } else {
            each(cards)
        }
    }

    /// Share and Export of a file that the editor can't take, nothing for any
    /// other. The same warning comes first.
    private func handOver(_ card: FileEditorCard) -> [KitAction] {
        guard card.handsOver else { return [] }
        let uses: [(label: String, use: FileEditorPicker.Use)] = [
            (String(localized: "Share"), .share), (sidecarText("bot_file_export"), .copy),
        ]
        return uses.map { label, use in
            KitAction(label: label) {
                asked = KitConfirmation(
                    title: label, message: sidecarText("bot_file_warning"),
                    action: KitAction(label: label) { controller?.handOver(card, as: use) }
                )
            }
        }
    }

    private func each(_ cards: [FileEditorCard]) -> some View {
        ForEach(cards) { card in
            KitSection {
                FileFoundCard(
                    card: card, isReading: screen.isReading, isEnabled: !screen.isBusy, onMail: onMail,
                    onOpen: { controller?.choose(card, draftId: $0) }, handOver: handOver(card)
                )
            }
        }
    }
}
