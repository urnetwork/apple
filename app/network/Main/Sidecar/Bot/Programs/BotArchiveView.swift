//
//  BotArchiveView.swift
//  URnetwork
//
//  Exports a program to a file (DESIGN-UI T15) or shares it by a link (T16).
//  Both begin with what to take, may let a model make a smaller one for a
//  goal, and show all of what leaves before it does.
//

import SwiftUI
import URnetworkSdk

struct BotArchiveView: View {
    let programId: String
    let isSharing: Bool
    let onDone: () -> Void

    var body: some View {
        SidecarScreen(
            open: { BotArchiveController($0, programId: programId, isSharing: isSharing) }
        ) { screen, controller in
            BotArchivePage(
                screen: screen ?? BotArchiveScreen(), isSharing: isSharing, controller: controller, onDone: onDone
            )
        }
    }
}

private struct BotArchivePage: View {
    private struct Edited: Identifiable {
        let id: String
        let proposal: BotArchiveScreen.Proposal
        let agent: BotArchiveScreen.Proposal.Agent
    }

    let screen: BotArchiveScreen
    let isSharing: Bool
    let controller: BotArchiveController?
    let onDone: () -> Void

    @State private var asked: KitConfirmation?
    @State private var edited: String?
    /// the copy the sdk writes, until the person placed it
    @StateObject private var held = BotProgramFileHolder()
    @State private var isPlacing = false
    /// it is where the person said
    @State private var isPlaced = false
    @State private var hasFileFailed = false
    /// why it isn't there, in the system's words
    @State private var placeProblem: String?

    private var title: String { isSharing ? String(localized: "Share") : sidecarText("programs_export") }

    var body: some View {
        KitScreen(title: title) {
            if screen.isChoosing {
                choices
            }
            // of the whole program it stands among what to take
            if isSharing, screen.isForGoal, screen.contents != nil {
                audiences
            }
            if let contents = screen.contents {
                BotArchiveContentsPage(
                    screen: screen, contents: contents, isSharing: isSharing, controller: controller
                )
            } else if let proposal = screen.proposal {
                BotArchiveProposalPage(screen: screen, proposal: proposal, controller: controller) { edited = $0 }
            } else if let terms = screen.editorTerms {
                BotArchiveEditorPage(terms: terms, review: screen.editor, controller: controller)
            }
            KitRequestEnd()
        }
        .kitFoot(request: request) { foot }
        .kitConfirmation($asked)
        .sidecarSheet(open, id: \.id, onClose: { edited = nil }) { open in
            BotInstructionsSheet(name: open.agent.name, instructions: open.agent.instructions) {
                controller?.edit(open.proposal, agent: open.agent.name, instructions: $0)
                edited = nil
            }
        }
        // the sdk wrote what the review showed: it goes where the person says
        .onChange(of: screen.review.isDone) { isDone in
            if isDone, !isSharing {
                isPlacing = true
            }
        }
        .fileMover(isPresented: $isPlacing, file: held.file?.url) { result in
            switch result {
            case .success:
                placeProblem = nil
                isPlaced = true
                held.file = nil
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    placeProblem = error.localizedDescription
                }
            }
        }
    }

    /// What the foot agrees to: all that leaves, the smaller program, or what the
    /// model that makes it is shown.
    private var request: AnyHashable? {
        if !screen.isForGoal || screen.contents != nil {
            return screen.review.asked
        }
        if let proposal = screen.proposal {
            return proposal.isAccepted ? nil : AnyHashable(["proposal", String(proposal.version)])
        }
        return screen.editorTerms == nil ? nil : screen.editor.asked
    }

    private var open: Edited? {
        guard let edited, let proposal = screen.proposal, !proposal.isAccepted, screen.contents == nil,
              let agent = proposal.agents.first(where: { $0.name == edited && !$0.isLeftOut }) else { return nil }
        return Edited(id: agent.name, proposal: proposal, agent: agent)
    }

    // MARK: what to take

    @ViewBuilder
    private var choices: some View {
        KitSection {
            KitChoice(
                label: title,
                options: [
                    KitOption(
                        id: false, label: sidecarText("programs_whole"), detail: sidecarText("programs_manifest"),
                        isEnabled: !screen.review.isActing
                    ),
                    KitOption(
                        id: true, label: sidecarText("programs_smaller"), detail: sidecarText("programs_smaller_line"),
                        isEnabled: !screen.review.isActing
                    ),
                ],
                selected: screen.isForGoal,
                onSelect: { controller?.setForGoal($0) }
            )
        }
        if screen.isForGoal {
            KitSection {
                BotAnswerField(label: sidecarText("programs_goal"), held: screen.goal) { controller?.setGoal($0) }
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("programs_allow_history"),
                        end: .toggle(isOn: screen.allowsHistory) { controller?.setAllowsHistory($0) },
                        isWhole: true
                    )
                }
            }
        } else {
            if isSharing {
                audiences
            }
            if screen.takesDescription {
                KitSection {
                    BotAnswerField(
                        label: sidecarText("programs_share_description"), held: screen.description,
                        isEnabled: !screen.review.isActing
                    ) { controller?.setDescription($0) }
                    if screen.isDescriptionTooLong {
                        KitNote(text: sidecarText("bot_agents_too_long"), tone: .caution)
                    }
                }
            }
            KitSection(note: isSharing ? BotArchiveWords.history(for: screen.contents?.audience) : nil) {
                KitGroup {
                    KitRow(
                        title: sidecarText("programs_include_history"),
                        end: .toggle(isOn: screen.hasHistory) { controller?.setHistory($0) },
                        isEnabled: !screen.review.isActing,
                        isWhole: true
                    )
                }
            }
        }
    }

    /// Whom the link is for, where the network allows more than its members. What
    /// that means is said with what leaves, as it was reviewed.
    @ViewBuilder
    private var audiences: some View {
        if screen.isChoosingAudience, let audience = screen.audience {
            KitSection(title: sidecarText("programs_audience")) {
                KitChoice(
                    label: sidecarText("programs_audience"),
                    options: screen.audiences.map {
                        KitOption(
                            id: $0, label: BotArchiveWords.name(of: $0),
                            isEnabled: screen.contents != nil && !screen.review.isActing
                        )
                    },
                    selected: audience,
                    onSelect: { controller?.setAudience($0) }
                )
            }
        }
    }

    // MARK: the one act of each step

    @ViewBuilder
    private var foot: some View {
        if screen.review.isDone {
            done
        } else if screen.contents == nil, let proposal = screen.proposal, !proposal.isAccepted {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let problem = BotReviewWords.problem(screen.proposalProblemId) {
                    BotReviewProblem(text: problem)
                }
                KitButtonPair(
                    secondary: KitAction(
                        label: sidecarText("programs_discard"), isDanger: true, isEnabled: !screen.isDeciding
                    ) { askDiscard(proposal) },
                    primary: KitAction(
                        label: sidecarText("programs_accept"), isEnabled: proposal.canAccept, needsAll: true
                    ) { controller?.accept(proposal) },
                    isBusy: screen.isDeciding
                )
            }
        } else if screen.contents == nil, screen.proposal == nil, screen.isForGoal {
            BotReviewFoot(
                review: screen.editor,
                act: sidecarText("programs_propose"),
                onChange: { controller?.back() },
                onReview: { controller?.reviewEditor() },
                onAct: { controller?.propose($0) }
            )
        } else {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if hasFileFailed {
                    BotReviewProblem(text: sidecarText("connected_apps_unconfirmed"))
                }
                BotReviewFoot(
                    review: isSharing ? screen.shareReview : screen.review,
                    act: title,
                    onChange: screen.isForGoal ? { controller?.back() } : nil,
                    onReview: { controller?.review() },
                    onAct: act
                )
            }
        }
    }

    @ViewBuilder
    private var done: some View {
        if isSharing || isPlaced || held.file == nil {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if isPlaced {
                    KitNote(text: sidecarText("programs_saved_file", sidecarSize(screen.writtenByteCount)))
                }
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onDone), weight: .primary, isFullWidth: true
                )
            }
        } else {
            // written, and in no place of the person's yet
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let placeProblem {
                    BotReviewProblem(text: placeProblem)
                }
                KitButton(
                    action: KitAction(label: String(localized: "Save")) { isPlacing = true }, weight: .primary,
                    isFullWidth: true
                )
            }
        }
    }

    private func act(_ reviewVersion: Int64) {
        if isSharing {
            controller?.share(reviewVersion)
            return
        }
        // each try has a place of its own: the sdk writes where nothing stands
        held.file = BotProgramFile.empty()
        hasFileFailed = held.file == nil
        if let file = held.file {
            controller?.export(reviewVersion, path: file.path)
        }
    }

    private func askDiscard(_ proposal: BotArchiveScreen.Proposal) {
        asked = KitConfirmation(
            title: sidecarText("programs_discard_title"),
            message: sidecarText("programs_discard_body"),
            action: KitAction(label: sidecarText("programs_discard"), isDanger: true) { controller?.discard(proposal) }
        )
    }
}

/// What the model that makes the smaller one is sent, and what its provider
/// sees, before it is asked.
private struct BotArchiveEditorPage: View {
    let terms: BotArchiveScreen.EditorTerms
    let review: BotReview
    let controller: BotArchiveController?

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("programs_goal"), supporting: terms.goal)
                KitRow(title: sidecarText("bot_run_models_title"), end: .value(terms.model), isWhole: true)
                KitRow(
                    title: sidecarText("programs_allow_history"),
                    end: .value(terms.allowsHistory ? String(localized: "On") : String(localized: "Off")),
                    isWhole: true
                )
            }
        }
        BotReviewAsks(review: review, onRetry: { controller?.retry() }) { controller?.acceptEditor(review, $0, $1) }
    }
}

/// The smaller program as a model wrote it: each agent, what changed in its
/// words, and what is left out.
private struct BotArchiveProposalPage: View {
    let screen: BotArchiveScreen
    let proposal: BotArchiveScreen.Proposal
    let controller: BotArchiveController?
    let onEdit: (_ agent: String) -> Void

    private var canChange: Bool { !proposal.isAccepted && !screen.isDeciding }

    var body: some View {
        if proposal.isUntrusted {
            KitPageNote(sidecarText("bot_run_untrusted_text"))
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: proposal.name,
                    supporting: KitRules.facts([proposal.about, proposal.goal, proposal.model]),
                    isWhole: true
                )
            }
        }
        ForEach(proposal.agents) { agent in
            KitSection(title: agent.id == proposal.agents.first?.id ? sidecarText("bot_agents_title") : nil) {
                KitGroup { rows(agent) }
            }
        }
        // the history the model named goes only when it is chosen, once the
        // program is accepted
        if proposal.isAccepted, !proposal.citations.isEmpty {
            KitSection(title: String(localized: "History")) {
                KitRows(rows: proposal.citations) { citation in
                    KitRow(
                        title: citation.agent,
                        supporting: String(citation.id.prefix(12)),
                        end: .toggle(isOn: citation.isIncluded) { controller?.setCitation(proposal, citation.id, $0) },
                        isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func rows(_ agent: BotArchiveScreen.Proposal.Agent) -> some View {
        KitRow(
            title: agent.name,
            supporting: KitRules.facts(
                [agent.role, agent.model, agent.profile]
                    + BotProgramGraph.lines(of: agent.name, in: proposal.edges)
                    + [agent.hiddenCount == 0 ? nil : sidecarText("programs_hidden_characters", agent.hiddenCount)]
            ),
            end: end(agent),
            isWhole: true
        )
        // what changed, or all of it for an agent whose words are new
        if let diff = agent.diff {
            BotDiffText(lines: diff)
        } else if !agent.isLeftOut {
            KitCardText(text: agent.instructions)
        }
        if agent.needsPlan {
            KitCardText(
                text: sidecarText(
                    "programs_choose_plan_model", sidecarName(agent.model), sidecarName(agent.name),
                    sidecarName(proposal.name)
                ),
                isLarge: true
            )
            KitRow(
                title: sidecarText("programs_accept"),
                end: .toggle(isOn: agent.isPlanAccepted) { controller?.acceptPlan(proposal, agent: agent.name, $0) },
                isEnabled: canChange,
                isWhole: true
            )
        }
    }

    private func end(_ agent: BotArchiveScreen.Proposal.Agent) -> KitEnd {
        if agent.isLeftOut {
            return .value(sidecarText("programs_left_out"))
        }
        return canChange ? .act(KitAction(label: sidecarText("programs_edit")) { onEdit(agent.name) }) : .none
    }
}

/// All of what leaves, before it does; after, the link to it.
private struct BotArchiveContentsPage: View {
    let screen: BotArchiveScreen
    let contents: BotArchiveScreen.Contents
    let isSharing: Bool
    let controller: BotArchiveController?

    var body: some View {
        BotReviewPending(review: screen.review)
        if isSharing, screen.review.isDone {
            KitSection {
                KitGroup {
                    KitRow(
                        title: String(localized: "Copy link"), supporting: sidecarAddress(contents.link),
                        end: .none, isWhole: true
                    ) { KitCopy.copy(contents.link) }
                    ShareLink(item: contents.link) {
                        KitRow(title: String(localized: "Share"), end: .go())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if isSharing, let audience = contents.audience {
            self.audience(audience)
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: contents.name, supporting: KitRules.facts([contents.about, contents.goal]), isWhole: true
                )
                ForEach(contents.counts) {
                    KitRow(title: BotArchiveWords.count($0.id), end: .value($0.count.formatted()))
                }
                KitRow(
                    title: String(localized: "History"),
                    end: .value(contents.hasHistory ? String(localized: "On") : String(localized: "Off"))
                )
                if 0 < contents.byteCount {
                    KitRow(title: sidecarText("programs_size"), end: .value(sidecarSize(contents.byteCount)))
                }
            }
        }
        if !contents.agents.isEmpty {
            KitSection(title: sidecarText("bot_agents_title")) {
                KitRows(rows: contents.agents) { KitRow(title: $0.name, end: .value($0.model), isWhole: true) }
            }
        }
        if 0 < contents.removedCount {
            KitSection(title: sidecarText("programs_removed")) {
                KitRows(rows: contents.removed) {
                    KitRow(title: $0.id, end: .value($0.count.formatted()), isWhole: true)
                }
            }
        }
        if !contents.binary.isEmpty {
            KitSection(title: sidecarText("programs_unread_files")) {
                KitRows(rows: contents.binary) { file in
                    KitRow(
                        title: KitRules.facts([file.type, sidecarSize(file.byteCount)]) ?? "",
                        supporting: String(file.id.prefix(12)),
                        end: .toggle(isOn: file.isIncluded) { controller?.setBinary(screen.review, file.id, $0) },
                        isEnabled: !screen.review.isActing && !screen.review.isReviewing && !screen.review.isPending
                            && !screen.review.isDone,
                        isWhole: true
                    )
                }
            }
        }
        if !contents.servers.isEmpty {
            KitSection(title: sidecarText("programs_served_by")) {
                KitRows(rows: contents.servers) { server in
                    KitRow(
                        title: server.name.isEmpty ? String(server.id.prefix(12)) : server.name,
                        supporting: server.isEnclave ? sidecarText("programs_place_enclave") : nil,
                        isWhole: true
                    )
                }
            }
        }
        if !contents.lines.isEmpty {
            KitSection(title: sidecarText("programs_approval_says")) {
                KitGroup {
                    ForEach(Array(contents.lines.enumerated()), id: \.offset) { _, line in
                        KitCardText(text: line, isLarge: true)
                    }
                }
            }
        }
    }

    /// What the link shows and to whom, before it is made and after, and whether
    /// anything will answer it.
    @ViewBuilder
    private func audience(_ audience: BotShareAudience) -> some View {
        let answers = KitRules.facts([
            BotArchiveWords.warning(contents.warningId),
            contents.isUntilIndexer ? sidecarText("programs_share_until_indexer") : nil,
        ])
        KitPageNote(BotArchiveWords.link(for: audience))
        if screen.isChoosingAudience {
            // the choice above names it
            KitPageNote(BotArchiveWords.notice(for: audience))
            KitPageNote(answers)
        } else {
            KitSection(note: BotArchiveWords.notice(for: audience)) {
                KitGroup {
                    KitRow(
                        title: sidecarText("programs_audience"), supporting: answers,
                        end: .value(BotArchiveWords.name(of: audience)), isWhole: true
                    )
                }
            }
        }
    }
}

/// One agent's instructions, changed whole. The proposal then comes back from
/// the core as another.
private struct BotInstructionsSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var typed: String

    let name: String
    let instructions: String
    let onSave: (String) -> Void

    init(name: String, instructions: String, onSave: @escaping (String) -> Void) {
        self.name = name
        self.instructions = instructions
        self.onSave = onSave
        _typed = State(initialValue: instructions)
    }

    var body: some View {
        KitSheet(heading: name) {
            KitSection {
                TextField("", text: $typed, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(6...)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(ThemePalette.typedTextColor)
                    .accessibilityLabel(Text(verbatim: sidecarText("agent_prefs_instructions")))
                    .modifier(BotFieldShape())
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Save"), isEnabled: typed != instructions) { onSave(typed) },
                weight: .primary, isFullWidth: true
            )
        }
    }
}

/// Lines taken out and put in, each with its sign beside its color, and how
/// many the same were left out between. A line wraps and is never cut.
struct BotDiffText: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let lines: [BotDiffLine]
    // what each side is called for a screen reader
    var added = sidecarText("programs_diff_added")
    var removed = sidecarText("programs_diff_removed")

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                self.line(line)
            }
        }
        .padding(.bottom, KitSpace.m)
        // code, and what is written over it, reads left to right
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder
    private func line(_ line: BotDiffLine) -> some View {
        switch line.kindId {
        case SdkSidecarDiffAdded: row("+", line.text, tone: .good, spoken: added)
        case SdkSidecarDiffRemoved: row("−", line.text, tone: .danger, spoken: removed)
        case SdkSidecarDiffFold:
            Text(verbatim: sidecarText("programs_diff_same", line.count))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.xs)
        default: row(" ", line.text, tone: nil, spoken: nil)
        }
    }

    private func row(_ sign: String, _ text: String, tone: KitTone?, spoken: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Text(verbatim: sign)
                .accessibilityHidden(true)
            if text.contains("\t") {
                KitCodeText(
                    text: text,
                    tints: tone.map {
                        [KitCodeTint(range: NSRange(location: 0, length: text.utf16.count), color: $0.textColor)]
                    } ?? [],
                    hasArrows: false
                )
                .alignmentGuide(.firstTextBaseline) { _ in KitTextFace.code.font(at: dynamicTypeSize).ascender }
            } else {
                Text(verbatim: text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(themeManager.currentTheme.kitCodeFont)
        .foregroundColor(tone?.textColor ?? themeManager.currentTheme.textColor)
        .padding(.horizontal, KitSpace.edge)
        .background(tone?.tint ?? .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityValue(Text(verbatim: spoken ?? ""))
    }
}

enum BotArchiveWords {
    /// What the core counted; a kind this app has no word for keeps the
    /// core's own.
    static func count(_ kindId: String) -> String {
        switch kindId {
        case "agents": return sidecarText("bot_agents_title")
        case "edges": return String(localized: "Connections")
        case "inputs": return sidecarText("programs_inputs")
        case "sessions": return String(localized: "Sessions")
        case "messages": return sidecarText("programs_count_messages")
        case "untrusted": return sidecarText("programs_count_untrusted")
        case "omitted": return sidecarText("programs_count_omitted")
        case "private runs": return sidecarText("programs_count_private")
        case "files": return sidecarText("templates_new_files")
        case "binary files": return sidecarText("programs_unread_files")
        case "outside mail": return sidecarText("programs_count_mail")
        case "calendar events": return sidecarText("programs_count_calendar")
        case "fetched pages": return sidecarText("programs_count_pages")
        case "file reads": return sidecarText("programs_count_reads")
        case "web searches": return sidecarText("programs_count_searches")
        case "connected services": return sidecarText("settings_connected_services")
        default: return kindId
        }
    }

    /// Whom a link that was made is for, and what the network's own setting makes
    /// of it now. Nil where this version doesn't know one of the two: nothing is
    /// then said of who can open it.
    static func audience(_ id: String, now nowId: String) -> String? {
        guard let audience = BotShareAudience(id) else { return nil }
        if nowId.isEmpty {
            return KitRules.facts([name(of: audience), sidecarText("programs_share_closed")])
        }
        switch (audience, BotShareAudience(nowId)) {
        case (.team, .team), (.anyone, .anyone): return name(of: audience)
        case (.anyone, .team): return KitRules.facts([name(of: audience), sidecarText("programs_share_held")])
        default: return nil
        }
    }

    static func name(of audience: BotShareAudience) -> String {
        switch audience {
        case .team: return String(localized: "Your network")
        case .anyone: return sidecarText("bridge_visitor_accounts")
        }
    }

    /// What a link shows, and to whom.
    static func link(for audience: BotShareAudience) -> String {
        switch audience {
        case .team: return sidecarText("programs_link_warning")
        case .anyone: return sidecarText("programs_link_warning_accounts")
        }
    }

    /// What strangers read of the program; nil where there are none.
    static func notice(for audience: BotShareAudience) -> String? {
        audience == .anyone ? sidecarText("programs_share_accounts_notice") : nil
    }

    /// What the history would show strangers; nil where there are none, or it
    /// isn't known.
    static func history(for audience: BotShareAudience?) -> String? {
        audience == .anyone ? sidecarText("programs_share_accounts_history") : nil
    }

    /// Whether a device will answer the link; nil where one does.
    static func warning(_ warningId: String) -> String? {
        switch warningId {
        case "": return nil
        case SdkSidecarShareNoneAlwaysOn: return sidecarText("programs_share_not_always")
        case SdkSidecarShareNone: return sidecarText("programs_share_none")
        default: return sidecarText("programs_share_unproved")
        }
    }
}
