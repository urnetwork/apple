//
//  BotThreadRowView.swift
//  URnetwork
//
//  One row of a run's transcript (DESIGN-UI T1). All of it is someone else's
//  words, so it is never read as markup; what the app says is from the row's
//  kind and states.
//

import SwiftUI
import URnetworkSdk

/// What a row of the transcript opens.
struct BotThreadLinks {
    /// where the run is, "" for this device
    var deviceName = ""
    /// a search result's https page, in the person's browser
    var page: (String) -> Void = { _ in }
    /// the whole output of a tool, by its row
    var output: (String) -> Void = { _ in }
    /// a job of the run, by its id
    var stopJob: (String) -> Void = { _ in }
    /// a file that an answer names, in the folder of an agent (T44)
    var file: (_ path: String, _ agentId: String) -> Void = { _, _ in }
    /// what the record holds of a message
    var erase: (_ runId: String, _ entryIds: String) -> Void = { _, _ in }
    /// the question about a message that a removed device erased
    var review: ((_ entryIds: String) -> Void)?
    // nil where the session is another harness's, which has them
    /// something the run left open (T35)
    var leftOpen: ((String) -> Void)?
    /// the plan (T25)
    var plan: (() -> Void)?
    /// the models, for another try with a stronger one
    var models: (() -> Void)?
    /// the calendars of Settings
    var calendars: (() -> Void)?
    /// a row shows that names this disclosure
    var disclosure: (String) -> Void = { _ in }

    /// The sdk gives no other kind, and a link of a page someone else wrote
    /// opens nothing but a page.
    static func page(_ openURL: OpenURLAction) -> (String) -> Void {
        { text in
            if let url = URL(string: text), url.scheme?.lowercased() == "https" {
                openURL(url)
            }
        }
    }
}

/// Names a part that nobody checked to a screen reader. It marks nothing on
/// the screen.
private struct BotNotCheckedPart: ViewModifier {
    let isNotChecked: Bool

    func body(content: Content) -> some View {
        if isNotChecked {
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(verbatim: sidecarText("thread_not_checked_part")))
        } else {
            content
        }
    }
}

/// Drawn again only for its own version and its own text: a word that comes
/// in one row leaves the others alone.
struct BotThreadRowView: View, Equatable {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.botRedaction) private var redaction

    let row: BotThreadRow
    let text: String
    /// the line of who saw a search, from the signed policy. Nil until it is
    /// read, and then no result shows
    let disclosure: String?
    /// the card of the call that the run waited for, where it is still here
    var callRowId: String?
    /// nil for a row whose job can't be stopped from here
    var jobStop: BotJobStop?
    let links: BotThreadLinks
    /// goes to another row of the transcript
    var onRow: (String) -> Void = { _ in }

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.row == right.row && left.text == right.text && left.disclosure == right.disclosure
            && left.callRowId == right.callRowId && left.jobStop == right.jobStop
    }

    /// Text that goes on stands at the row it goes on from, and a line about
    /// what is over it nearer than the next thing.
    static func gap(over row: BotThreadRow) -> CGFloat {
        if row.continues {
            return 0
        }
        switch row.part {
        case .line(let line) where line.whatId == SdkSidecarThreadLinePlanCut: return KitSpace.m
        case .status, .line: return KitSpace.s
        default: return KitSpace.m
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Self.gap(over: row))
            .environment(\.botErase, erase)
            .modifier(BotNotCheckedPart(isNotChecked: row.isNotChecked))
    }

    /// Nil while the record holds nothing of it.
    private var erase: (() -> Void)? {
        row.entryIds.isEmpty ? nil : { [row, links] in links.erase(row.runId, row.entryIds) }
    }

    @ViewBuilder
    private var content: some View {
        if row.goneId == SdkSidecarThreadGoneHidden {
            hidden
        } else if !row.goneId.isEmpty {
            detail(BotRunWords.gone(row.goneId))
        } else {
            switch row.part {
            case .tool(let tool):
                BotToolCard(
                    rowId: row.id, tool: tool, output: text, disclosure: disclosure, jobStop: jobStop, links: links
                )
            case .status(let status):
                if let pill = ModelTierWords.pill(status.tierId) {
                    BotStatusLine(status: status, pill: pill)
                } else if let words = BotRunWords.status(status) {
                    detail(words, color: themeManager.currentTheme.textFaintColor)
                }
            case .approval(let approval):
                self.approval(approval)
            case .request(let request):
                self.request(request)
            case .plan(let plan):
                BotPlanCard(plan: plan, onOpen: links.plan)
            case .review(let review):
                BotReviewCard(review: review)
            case .result(let result):
                BotResultCard(result: result, links: links)
            case .line(let line) where line.whatId == SdkSidecarThreadLinePlanCut:
                BotPlanCutCard(line: line, onOpen: links.plan)
            case .line(let line):
                if let callRowId {
                    Button { onRow(callRowId) } label: {
                        self.line(line)
                            .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    self.line(line)
                }
            case nil:
                switch row.kindId {
                case SdkSidecarThreadUser: prompt
                case SdkSidecarThreadThinking: BotThinking(row: row, text: text)
                default: answer
                }
            }
        }
    }

    private func detail(_ text: String, color: Color? = nil) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(color ?? themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Its text is kept, so the thread's own Erase works on it too, and its
    /// Review asks whether to show it again.
    @ViewBuilder
    private var hidden: some View {
        VStack(alignment: .leading, spacing: 0) {
            hiddenWords
            if let review = links.review, !row.entryIds.isEmpty {
                KitButton(
                    action: KitAction(label: sidecarText("thread_gone_hidden_review")) { review(row.entryIds) },
                    weight: .text
                )
            }
        }
    }

    @ViewBuilder
    private var hiddenWords: some View {
        let words = detail(BotRunWords.hidden(by: row.goneDeviceName))
        if let erase {
            words
                .contextMenu {
                    Button(role: .destructive, action: erase) {
                        Text(verbatim: sidecarText("record_erase_menu"))
                    }
                }
                .accessibilityAction(named: Text(verbatim: sidecarText("record_erase_menu")), erase)
        } else {
            words
        }
    }

    // MARK: what was said

    /// The person's own words stand out by their mark and weight; a program's
    /// or another agent's by neither.
    @ViewBuilder
    private var prompt: some View {
        if let guestName = row.guestName, !row.continues {
            detail(BotRunWords.from(guest: guestName))
                .padding(.bottom, KitSpace.xs)
        }
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
            Text(verbatim: "›")
                .foregroundColor(themeManager.currentTheme.accentTextColor)
                .opacity(row.continues ? 0 : 1)
                .accessibilityHidden(true)
            BotRunText(
                text: text,
                color: row.isPerson ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(themeManager.currentTheme.kitBodyFont)
    }

    @ViewBuilder
    private var answer: some View {
        if text.isEmpty && row.isWriting {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel(Text(verbatim: sidecarText("bot_work_working")))
        } else {
            // a selection in what still grows would not hold
            if row.isWriting {
                Text(verbatim: text)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            } else {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    BotRunText(text: text, color: themeManager.currentTheme.textColor)
                    BotAnswerFiles(text: text, onOpen: links.file)
                }
            }
        }
    }

    // MARK: what was decided. The ones that wait stand over the composer

    private func approval(_ approval: BotThreadApproval) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            detail(KitRules.facts([BotRunWords.approval(approval), approval.note]) ?? "")
            if approval.isTainted {
                detail(sidecarText("private_outside"), color: KitTone.caution.textColor)
            }
            ApprovalRequest(
                approval: approval.request, isCut: approval.isShortened, selectionAction: redaction?.selectionAction
            )
        }
    }

    private func request(_ request: BotThreadRequest) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            detail(KitRules.facts([
                // the core's own title of it is in English
                request.purposeId == SdkSidecarRunPurposeModelFailure
                    ? sidecarText("bot_run_model_stopped_unnamed") : request.title,
                request.isClosed ? sidecarText("bot_run_request_answered") : nil,
            ]) ?? "")
            if !request.message.isEmpty {
                detail(request.message, color: themeManager.currentTheme.textFaintColor)
            }
            if request.maybeCharged {
                detail(sidecarText("bot_run_maybe_charged"), color: themeManager.currentTheme.textFaintColor)
            }
        }
    }

    // MARK: a line about the run

    @ViewBuilder
    private func line(_ line: BotThreadLine) -> some View {
        if let words = BotRunWords.line(line) {
            VStack(alignment: .leading, spacing: 0) {
                detail(
                    KitRules.facts([words, isOthers(line) ? sidecarText("bot_run_untrusted_text") : nil]) ?? "",
                    color: color(of: line)
                )
                if let more = Self.more(of: line) {
                    BotRunText(text: more, style: .detail, color: themeManager.currentTheme.textColor)
                }
            }
        }
    }

    /// Someone else's words are among it. Of a wait only its time shows, and
    /// of a failure only its cause.
    private func isOthers(_ line: BotThreadLine) -> Bool {
        row.isUntrusted && ![
            SdkSidecarThreadLineWaited, SdkSidecarThreadLineFailed, SdkSidecarThreadLineCompactFailed,
        ].contains(line.whatId)
    }

    private func color(of line: BotThreadLine) -> Color? {
        switch line.whatId {
        case SdkSidecarThreadLineFailed, SdkSidecarThreadLineCompactFailed:
            return themeManager.currentTheme.dangerColor
        case SdkSidecarThreadLinePickWarning, SdkSidecarThreadLinePlanLimit, SdkSidecarThreadLineNotesNotStored:
            return KitTone.caution.textColor
        default:
            return nil
        }
    }

    /// What a run said of its problem, or why it failed: the core's own words
    /// for that are for a log.
    private static func more(of line: BotThreadLine) -> String? {
        line.whatId == SdkSidecarThreadLineProblem && !line.text.isEmpty
            ? line.text : BotRunWords.failed(line.failedId)
    }
}

/// A command or its output on the page itself: whole, and left to right in
/// every language.
struct BotCodeText: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.botRedaction) private var redaction

    let text: String
    var isMuted = false

    var body: some View {
        // SwiftUI's text can't be told where a tab goes
        if text.contains("\t") {
            KitCodeText(
                text: text, isMuted: isMuted, hasArrows: false, selectionAction: redaction?.selectionAction
            )
        } else {
            BotRunText(
                text: text,
                style: .code,
                color: isMuted ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// Something with more to it than it shows at first: all that shows then is
/// its one touch. Open, only its head closes it, so what it holds can be
/// selected.
private struct BotFoldable<Head: View, Folded: View, Whole: View>: View {
    let canOpen: Bool
    @Binding var isOpen: Bool
    @ViewBuilder let head: Head
    @ViewBuilder let folded: Folded
    @ViewBuilder let whole: Whole

    var body: some View {
        if canOpen {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Button {
                    isOpen.toggle()
                } label: {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        head
                        if !isOpen {
                            // a text view of the system's would take the touch
                            folded
                                .environment(\.botRedaction, nil)
                                .environment(\.botErase, nil)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(verbatim: isOpen ? sidecarText("bot_run_show_less") : sidecarText("bot_run_show_more")))
                if isOpen {
                    whole
                }
            }
        } else {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                head
                whole
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// What the model thought: its last lines while it writes, its first ones
/// after, and the rest with a tap.
private struct BotThinking: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isOpen = false

    let row: BotThreadRow
    let text: String

    private static let lineCount = 3

    var body: some View {
        let folded = BotFold.lines(text, Self.lineCount, fromEnd: row.isWriting)
        BotFoldable(canOpen: folded != nil, isOpen: $isOpen) {
            if !row.continues || folded != nil {
                Text(verbatim: sidecarText("bot_run_thinking"))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        } folded: {
            words(folded ?? "")
        } whole: {
            words(String(BotFold.trimmed(text)))
        }
    }

    private func words(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
            .multilineTextAlignment(.leading)
    }
}

/// The email that a call read: whose inbox it is in, by its address in EVS,
/// then who sent it and its subject.
private struct BotMailRead: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let mail: BotThreadTool.Mail

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if !mail.address.isEmpty {
                Text(verbatim: "ur://mail/" + mail.address)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .environment(\.layoutDirection, .leftToRight)
            }
            if let words = KitRules.facts([mail.sender, mail.subject].map { $0.isEmpty ? nil : sidecarName($0) }) {
                Text(verbatim: words)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
        }
        .font(themeManager.currentTheme.kitCodeFont)
        .multilineTextAlignment(.leading)
    }
}

/// The call ended well, and added nothing: it stands open, whatever of the call
/// is folded. It says what that call came to, and nothing of the calendar now.
private struct BotCalendarNotAdded: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let notAdded: BotThreadTool.NotAdded
    /// nil where the calendars can't be opened from here
    let onCalendars: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text(verbatim: sidecarText("calendar_not_added"))
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            if !notAdded.titles.isEmpty || !notAdded.offer.isEmpty {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    Text(verbatim: sidecarText("calendar_not_added_proposed"))
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    if notAdded.offer.isEmpty {
                        titles
                    } else {
                        CalendarOfferEvents(offer: notAdded.offer) { titles }
                    }
                }
                .font(themeManager.currentTheme.kitDetailFont)
            }
            if let onCalendars {
                KitButton(action: KitAction(label: sidecarText("calendar_links_title"), run: onCalendars))
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, KitSpace.edge)
        .padding(.bottom, KitSpace.m)
    }

    private var titles: some View {
        ForEach(Array(BotRunWords.notAdded(notAdded).enumerated()), id: \.offset) { _, line in
            Text(verbatim: line)
                .foregroundColor(themeManager.currentTheme.textColor)
        }
    }
}

/// A call: its name, what it was called with, how it stands; under that the
/// end of its output, or what an edit changed.
private struct BotToolCard: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isOpen = false

    let rowId: String
    let tool: BotThreadTool
    let output: String
    let disclosure: String?
    let jobStop: BotJobStop?
    let links: BotThreadLinks

    private static let lineCount = 3
    /// a quicker call shows no time
    private static let shownMillis: Int64 = 1000

    var body: some View {
        let folded = BotFold.lines(output, Self.lineCount, fromEnd: true)
        let hasMore = tool.diff.map { Self.lineCount < $0.lines.count } ?? (folded != nil)
        KitGroup {
            BotFoldable(canOpen: hasMore && tool.search == nil, isOpen: $isOpen) {
                HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                    call
                        .font(themeManager.currentTheme.kitCodeFont)
                        .lineLimit(isOpen ? nil : 1)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                    state
                }
                if let mail = tool.mail {
                    BotMailRead(mail: mail)
                }
                if let facts {
                    Text(verbatim: facts)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .multilineTextAlignment(.leading)
                }
            } folded: {
                if let diff = tool.diff {
                    changes(Array(diff.lines.prefix(Self.lineCount)))
                } else if let folded {
                    BotCodeText(text: folded, isMuted: true)
                }
            } whole: {
                if let diff = tool.diff {
                    changes(diff.lines)
                    if 0 < diff.omittedLineCount {
                        BotCodeText(text: "…", isMuted: true)
                    }
                } else if tool.search == nil, !BotFold.trimmed(output).isEmpty {
                    BotCodeText(text: String(BotFold.trimmed(output)), isMuted: true)
                }
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
            if let notAdded = tool.notAdded {
                BotCalendarNotAdded(notAdded: notAdded, onCalendars: links.calendars)
            }
            if let search = tool.search {
                // what it found shows only with who saw it: its provider and
                // its tier, or from an older core the words the person
                // accepted it with
                if disclosure != nil || !search.providerName.isEmpty || !search.passedOver.isEmpty {
                    results(search, disclosure: disclosure)
                }
            } else if isOpen || !hasMore, tool.canReadOutput, 0 < tool.omittedLineCount {
                KitRow(title: sidecarText("bot_agents_show_all"), end: .go()) { links.output(rowId) }
            }
            switch jobStop {
            case .offered:
                KitButton(action: KitAction(label: sidecarText("run_act_stop_job")) { links.stopJob(tool.jobId) }, weight: .text)
                    .padding(.horizontal, KitSpace.edge)
            case .running:
                KitNote(text: sidecarText("run_act_stopping"))
                    .padding(.bottom, KitSpace.m)
            case nil:
                EmptyView()
            }
        }
        .task(id: tool.search?.disclosureId) {
            if let id = tool.search?.disclosureId, !id.isEmpty {
                links.disclosure(id)
            }
        }
    }

    private var call: Text {
        let name = Text(verbatim: tool.name).foregroundColor(themeManager.currentTheme.accentTextColor)
        // a mail's id says nothing to a person
        guard !tool.summary.isEmpty, tool.mail == nil else { return name }
        return name + Text(verbatim: "  " + tool.summary).foregroundColor(themeManager.currentTheme.textColor)
    }

    @ViewBuilder
    private var state: some View {
        switch tool.stateId {
        case SdkSidecarThreadToolRunning:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel(Text(verbatim: sidecarText("bot_run_tool_running")))
        case SdkSidecarThreadToolFailed:
            word(sidecarText("bot_run_tool_failed"), color: themeManager.currentTheme.dangerColor)
        case SdkSidecarThreadToolDone:
            if Self.shownMillis <= tool.durationMillis {
                word(BotRunWords.seconds(millis: tool.durationMillis), color: themeManager.currentTheme.textMutedColor)
            }
        case SdkSidecarThreadToolBackground:
            KitChip(text: sidecarText("bot_run_tool_background"))
        case SdkSidecarThreadToolQueued:
            KitChip(text: sidecarText("attached_queued"))
        case SdkSidecarThreadToolParked:
            KitChip(text: sidecarText("bot_wait_parked"))
        default:
            KitChip(text: sidecarText("bot_run_stopped"))
        }
    }

    private func word(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(color)
    }

    /// The size of an edit, and what a parked call waits for or came to.
    private var facts: String? {
        KitRules.facts([
            tool.diff.map { "+\($0.addedCount.formatted()) −\($0.removedCount.formatted())" },
            waits.isEmpty ? nil : waits,
            BotRunWords.parkedOutcome(tool.parkedOutcomeId),
        ])
    }

    /// Two sentences where the run goes on meanwhile.
    private var waits: String {
        [
            BotRunWords.needs(tool.needsId, of: tool.needsOf, deviceName: links.deviceName),
            tool.stateId == SdkSidecarThreadToolParked ? sidecarText("bot_run_carries_on") : nil,
        ].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder
    private func changes(_ lines: [BotThreadTool.DiffLine]) -> some View {
        if lines.contains(where: { $0.text.contains("\t") }) {
            KitCodeText(
                text: lines.map(\.text).joined(separator: "\n"), isMuted: true, tints: Self.tints(lines),
                hasArrows: false
            )
        } else {
            Text(Self.words(lines))
                .font(themeManager.currentTheme.kitCodeFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private static func color(_ line: BotThreadTool.DiffLine) -> Color? {
        if line.isAdded { return KitTone.good.textColor }
        return line.isRemoved ? KitTone.danger.textColor : nil
    }

    private static func words(_ lines: [BotThreadTool.DiffLine]) -> AttributedString {
        var words = AttributedString()
        for (index, line) in lines.enumerated() {
            var part = AttributedString((index == 0 ? "" : "\n") + line.text)
            part.foregroundColor = color(line)
            words += part
        }
        return words
    }

    private static func tints(_ lines: [BotThreadTool.DiffLine]) -> [KitCodeTint] {
        var at = 0
        return lines.compactMap { line in
            let range = NSRange(location: at, length: line.text.utf16.count)
            at = NSMaxRange(range) + 1
            return color(line).map { KitCodeTint(range: range, color: $0) }
        }
    }

    @ViewBuilder
    private func results(_ search: BotThreadTool.Search, disclosure: String?) -> some View {
        ForEach(Array(search.results.enumerated()), id: \.offset) { _, found in
            KitRow(
                title: found.title.isEmpty ? found.url : found.title,
                supporting: BotLines.joined([found.site, found.excerpt]),
                end: found.url.isEmpty ? .none : .go(),
                supportingLines: 3,
                action: found.url.isEmpty ? nil : { links.page(found.url) }
            )
        }
        let cost = search.nanoUsd <= 0 ? nil : BotRunWords.price(search.nanoUsd)
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if search.providerName.isEmpty {
                KitNote(text: KitRules.facts([disclosure, cost]) ?? "")
            } else {
                KitPillLine(
                    words: sidecarName(search.providerName), pill: ModelTierWords.pill(search.tierId), after: cost
                )
                .padding(.horizontal, KitSpace.edge)
            }
            // a second company may have read the search: never left out
            ForEach(Array(search.passedOver.enumerated()), id: \.offset) { _, passed in
                KitNote(text: BotRunWords.passed(passed, to: search.providerName))
            }
        }
        .padding(.vertical, KitSpace.s)
    }
}

/// After an answer: its model with the tier that the call had, and what it
/// cost. A tap says who ran it and what was checked.
private struct BotStatusLine: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var isOpen = false

    let status: BotThreadStatus
    let pill: KitPill

    var body: some View {
        let more = KitRules.facts([
            status.providerName.isEmpty ? nil : sidecarName(status.providerName), status.holder,
            BotRunWords.seen(label: status.seenId),
        ])
        if let more {
            Button { isOpen.toggle() } label: {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    line
                    if isOpen {
                        Text(verbatim: more)
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(
                verbatim: isOpen ? sidecarText("bot_run_show_less") : sidecarText("bot_run_show_more")
            ))
        } else {
            line
        }
    }

    private var line: some View {
        KitPillLine(words: status.model, pill: pill, after: BotRunWords.costs(status))
    }
}

/// What changed in the plan, which opens it.
private struct BotPlanCard: View {
    let plan: BotThreadPlan
    let onOpen: (() -> Void)?

    var body: some View {
        KitGroup {
            KitRow(
                title: plan.isNewGoal && !plan.goal.isEmpty ? plan.goal : sidecarText("bot_work_plan_updated"),
                supporting: BotRunWords.plan(plan),
                end: onOpen == nil ? .none : .go(),
                action: onOpen
            )
            .accessibilityHint(Text(verbatim: onOpen == nil ? "" : sidecarText("bot_work_open_plan")))
            ForEach(plan.steps) { step in
                KitRow(
                    title: step.title,
                    supporting: step.note.isEmpty ? nil : step.note,
                    end: .value(BotRunWords.step(step.stateId)),
                    supportingLines: 2
                )
            }
        }
    }
}

/// A step that no longer fits before the deadline, and why (T26), both whole.
private struct BotPlanCutCard: View {
    let line: BotThreadLine
    let onOpen: (() -> Void)?

    var body: some View {
        KitGroup {
            KitRow(
                title: BotRunWords.line(line) ?? "",
                supporting: line.detail.isEmpty ? nil : line.detail,
                end: onOpen == nil ? .none : .go(),
                isWhole: true,
                action: onOpen
            )
            .accessibilityHint(Text(verbatim: onOpen == nil ? "" : sidecarText("bot_work_open_plan")))
        }
    }
}

/// The independent review of a delivery (T69), whole: only the request that
/// waits can answer it.
private struct BotReviewCard: View {
    let review: BotThreadReview

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    KitRow(
                        title: review.isPassed
                            ? sidecarText("delivery_review_passed") : sidecarText("delivery_review_failed"),
                        supporting: KitRules.facts([
                            review.model, sidecarText("delivery_review_check"), BotRunWords.price(review.nanoUsd),
                        ]),
                        end: BotRunWords.severity(review.severityId)
                            .map { .chip($0, review.isPassed ? .neutral : .danger) } ?? .none
                    )
                    if !review.reasons.isEmpty {
                        BotFindings(reasons: review.reasons)
                            .padding(.horizontal, KitSpace.edge)
                            .padding(.bottom, KitSpace.m)
                    }
                }
            }
            if !review.reasons.isEmpty {
                KitNote(text: sidecarText("delivery_review_reading"))
            }
        }
    }
}

/// What a run came to: whether it was checked, its tries, what it left open
/// and what it keeps for later runs.
private struct BotResultCard: View {
    @State private var isOpen = false

    let result: BotThreadResult
    let links: BotThreadLinks

    private var title: String {
        switch result.checkId {
        case "passed": return sidecarText("amp_checked")
        case "failed": return sidecarText("amp_failed")
        default: return sidecarText("amp_unchecked")
        }
    }

    var body: some View {
        let hasMore = !result.checkDetail.isEmpty || !result.attempts.isEmpty || !result.remembered.isEmpty
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitGroup {
                KitRow(
                    title: title,
                    supporting: result.checkDetail.isEmpty ? nil : result.checkDetail,
                    supportingLines: isOpen ? nil : 1,
                    action: hasMore ? { isOpen.toggle() } : nil
                )
                .accessibilityHint(Text(
                    verbatim: hasMore ? (isOpen ? sidecarText("bot_run_show_less") : sidecarText("bot_run_show_more")) : ""
                ))
                if isOpen {
                    ForEach(Array(result.attempts.enumerated()), id: \.offset) { _, attempt in
                        KitRow(
                            title: sidecarText("amp_attempt", attempt.index),
                            supporting: attempt.status.isEmpty ? nil : attempt.status,
                            end: .value(BotRunWords.price(attempt.nanoUsd))
                        )
                    }
                    ForEach(Array(result.remembered.enumerated()), id: \.offset) { _, text in
                        KitRow(title: text, supporting: sidecarText("amp_memory"), isWhole: true)
                    }
                }
            }
            if !result.leftOpen.isEmpty {
                KitSectionTitle(text: sidecarText("amp_left_open"))
                    .padding(.top, KitSpace.s)
                KitGroup {
                    ForEach(result.leftOpen) { item in
                        let open = item.canOpen ? links.leftOpen : nil
                        KitRow(
                            title: item.title,
                            supporting: KitRules.facts([
                                item.isUntrusted ? sidecarText("bot_run_untrusted_text") : nil, item.why,
                            ]),
                            end: open == nil ? .none : .go(),
                            action: open.map { open in { open(item.id) } }
                        )
                    }
                }
            }
            if result.canRetry, let models = links.models {
                KitButton(action: KitAction(label: sidecarText("amp_retry_model"), run: models))
            }
        }
    }
}

/// Texts under each other, the blank ones left out; nil for none.
enum BotLines {
    static func joined(_ lines: [String?]) -> String? {
        let kept = lines.compactMap { $0 }.filter { !BotFold.trimmed($0).isEmpty }
        return kept.isEmpty ? nil : kept.joined(separator: "\n")
    }
}
