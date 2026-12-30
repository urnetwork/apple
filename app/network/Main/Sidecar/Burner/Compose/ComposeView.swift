//
//  ComposeView.swift
//  URnetwork
//
//  A new message, an answer or one sent on, and what became of it once it went
//  (DESIGN-UI B12). It is in the Outbox from the first word on.
//

import SwiftUI
import URnetworkSdk

struct ComposeView: View {
    let place: ComposePlace
    let open: SidecarOpen<BurnerRoute>

    @State private var kept = ComposeKept()

    var body: some View {
        SidecarScreen(open: { [kept] in ComposeController($0, place: place, kept: kept) }) { screen, controller in
            ComposePage(screen: screen, controller: controller, kept: kept, open: open)
        }
    }
}

private struct ComposePage: View {
    let screen: ComposeScreen?
    let controller: ComposeController?
    let kept: ComposeKept
    let open: SidecarOpen<BurnerRoute>

    @StateObject private var texts = ComposeTexts()
    @StateObject private var picks = ComposePicks()
    @State private var confirmation: KitConfirmation?
    @State private var isChoosingFrom = false

    private var isForm: Bool { screen?.state == SdkSidecarMailComposeStateForm }

    var body: some View {
        page
            .onAppear(perform: take)
            .kitOnChange(of: screen?.version) { _ in take() }
            .kitConfirmation($confirmation)
            .burnerSheet(isChoosingFrom ? screen : nil, onClose: { isChoosingFrom = false }) { screen in
                ComposeFromSheet(froms: screen.froms, from: screen.from) { controller?.setFrom($0) }
            }
    }

    /// Takes what the controller has beside what it shows: the texts it gave
    /// the fields, where it keeps the message, and the words it waits for.
    private func take() {
        guard let screen, let controller else { return }
        texts.take(screen, from: controller)
        // the Outbox holds what the person wrote, and nothing of a form they
        // left as it came
        kept.key = screen.canDiscard || screen.isLocked || screen.sent != nil ? screen.key : ""
        if let quote = screen.quote {
            controller.setQuoteLine(ComposeWords.quote(quote))
        }
    }

    @ViewBuilder
    private var page: some View {
        if let screen, isForm {
            KitScreen(title: title, action: discard, menu: menu) {
                if screen.isFromLink {
                    // before the fields: these are not the person's own words
                    KitNote(text: sidecarText("burner_from_link"))
                        .padding(.top, KitSpace.s)
                }
                if screen.needsComputer {
                    // before it is written, not after
                    KitNote(text: sidecarText("burner_compose_needs_computer"))
                        .padding(.top, KitSpace.s)
                }
                ComposeFields(screen: screen, texts: texts, picks: picks, controller: controller) { isChoosingFrom = true }
                    .padding(.top, KitSpace.s)
                KitNote(text: ComposeWords.keeps(screen))
                    .padding(.top, KitSpace.s)
            }
            .burnerFoot(isShown: true) {
                ComposeFoot(screen: screen, picks: picks, controller: controller)
            }
        } else {
            KitScreen(title: title, menu: menu) {
                other
            }
            .burnerFoot(isShown: screen?.sent != nil) {
                if let sent = screen?.sent {
                    ComposeSentFoot(sent: sent, done: done, controller: controller)
                }
            }
        }
    }

    private var title: String {
        if let sent = screen?.sent {
            return OutboxWords.state(sent.state)
        }
        switch screen?.kind {
        case SdkSidecarMailComposeReply:
            return sidecarText("burner_reply")
        case SdkSidecarMailComposeForward:
            return sidecarText("burner_forward")
        default:
            return sidecarText("burner_new_message")
        }
    }

    private var done: KitAction {
        KitAction(label: String(localized: "Done")) { open.close() }
    }

    private var discard: KitAction? {
        guard let screen, screen.canDiscard else { return nil }
        return KitAction(label: sidecarText("burner_discard"), systemImage: "trash") {
            confirmation = KitConfirmation(
                title: sidecarText("burner_discard_title"),
                message: ComposeWords.keeps(screen),
                action: KitAction(label: sidecarText("burner_discard"), isDanger: true, run: leave)
            )
        }
    }

    private var menu: [KitAction] {
        if let sent = screen?.sent {
            // only its line in the Outbox goes, and it stays sent. One that waits is
            // taken back first
            guard sent.canRemove else { return [] }
            return [KitAction(label: sidecarText("burner_remove_outbox"), run: leave)]
        }
        guard isForm, let isOn = screen?.sendWhenApproved else { return [] }
        // the person's choice for this device, off until they make it: what
        // waits for their approval goes out as they give it
        return [
            KitAction(label: sidecarText("burner_send_when_approved"), isOn: isOn) {
                controller?.setSendWhenApproved(!isOn)
            },
        ]
    }

    private func leave() {
        controller?.discard()
        open.close()
    }

    // MARK: what stands in the form's place

    /// What is read, why nothing can be written, or what became of the
    /// message.
    @ViewBuilder
    private var other: some View {
        let shown = screen?.shown ?? .loading
        if let sent = screen?.sent {
            ComposeSentLines(
                sent: sent,
                onRetry: { controller?.retryOutcomes() },
                onWrite: { controller?.write(toAllowed: $0) }
            )
        } else if let stands {
            KitSection {
                KitMessage(text: stands)
            }
        } else {
            KitSection {
                KitRead(
                    // what was read is about to be a form
                    shown: shown.body == .content ? .loading : shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_gone")),
                    onRetry: { controller?.retry() }
                ) {}
            }
        }
    }

    private var stands: String? {
        switch screen?.state {
        case SdkSidecarMailComposeStateGone:
            return sidecarText("burner_gone")
        case SdkSidecarMailComposeStateNoAddress:
            return sidecarText("burner_no_from")
        case SdkSidecarMailComposeStateCategoryPaused:
            // from any other address an answer would say who the person is
            return sidecarText("burner_reply_category_paused")
        case SdkSidecarMailComposeStateCategoryEnded:
            return sidecarText("burner_reply_category_ended")
        default:
            return nil
        }
    }
}

/// The person's own addresses, one of which the message goes out from.
private struct ComposeFromSheet: View {
    @Environment(\.dismiss) private var dismiss

    let froms: [String]
    let from: String
    let onChoose: (String) -> Void

    private struct Address: Identifiable {
        let id: String
    }

    var body: some View {
        KitSheet(heading: sidecarText("burner_from")) {
            KitSection {
                KitRows(rows: froms.map(Address.init)) { address in
                    KitRow(
                        title: burnerAddress(address.id),
                        end: .choice(isChosen: address.id == from),
                        action: {
                            onChoose(address.id)
                            dismiss()
                        }
                    )
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel")) { dismiss() }, isFullWidth: true)
        }
    }
}

/// Done, and beside it what the person can still do: take back what waits for a
/// computer, or send again what was never confirmed.
private struct ComposeSentFoot: View {
    let sent: ComposeScreen.Sent
    let done: KitAction
    let controller: ComposeController?

    private var refusal: String? {
        sent.cancelErrorId.isEmpty ? nil : ComposeWords.cancelRefusal(sent.cancelErrorId)
    }

    var body: some View {
        let again = KitAction(label: sidecarText("burner_send_again")) { controller?.sendAgain() }
        VStack(spacing: 0) {
            if let refusal {
                BurnerLine(text: refusal, tone: .danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, KitSpace.s)
            }
            if sent.canCancel || sent.isCancelling {
                KitButtonPair(
                    secondary: KitAction(label: sidecarText("burner_cancel_send")) { controller?.cancelSend() },
                    primary: done,
                    isSecondaryBusy: sent.isCancelling
                )
                if sent.canSendAgain {
                    KitButton(action: again, weight: .text)
                }
            } else if sent.canSendAgain {
                KitButtonPair(secondary: again, primary: done)
            } else {
                KitButton(action: done, weight: .primary, isFullWidth: true)
            }
        }
        .onChange(of: refusal) { words in
            if let words {
                KitAnnouncement.say(words)
            }
        }
    }
}

/// What stands in the message's way, what the last try came to, and Send.
private struct ComposeFoot: View {
    let screen: ComposeScreen
    @ObservedObject var picks: ComposePicks
    let controller: ComposeController?

    var body: some View {
        VStack(spacing: 0) {
            // a message to many domains keeps room to write
            BurnerCapped(maxHeight: 120) {
                lines
            }
            KitButton(
                // after an approval given elsewhere, or where nobody can tell
                action: KitAction(
                    label: screen.isWaiting || screen.isMaybeSent
                        ? sidecarText("burner_send_again") : sidecarText("burner_send"),
                    isEnabled: screen.canSend
                ) {
                    controller?.sendMail()
                },
                weight: .primary,
                isFullWidth: true,
                isBusy: screen.isSending
            )
            .keyboardShortcut(.return, modifiers: .command)
            if screen.canEdit {
                KitButton(
                    action: KitAction(label: sidecarText("burner_edit_message")) { controller?.edit() },
                    weight: .text
                )
            }
        }
        .onChange(of: standing?.words) { words in
            if let words {
                KitAnnouncement.say(words)
            }
        }
    }

    /// What the last Send came to.
    private var standing: (words: String, tone: KitTone, more: String?)? {
        if screen.isOnApproval {
            return (String(localized: "Waiting for approval"), .caution, sidecarText("burner_approval_sends"))
        }
        if screen.isWaiting {
            return (sidecarText("burner_waiting"), .caution, sidecarText("burner_waiting_line"))
        }
        // the person sends it once more on purpose, which `lines` says too
        if screen.isMaybeSent, !screen.isAgain {
            return (sidecarText("burner_maybe_sent"), .caution, nil)
        }
        // nothing is wrong with the message, and it stays in the outbox
        if screen.isRefused, screen.errorId == "MAIL_BUSY" {
            return (sidecarText("burner_send_busy"), .caution, nil)
        }
        if screen.isRefused, let sentBefore = ComposeWords.sentBefore(screen.sentBeforeAt) {
            return (sentBefore, .danger, nil)
        }
        if screen.isRefused {
            return (sidecarText("burner_not_sent"), .danger, ComposeWords.refusal(screen.errorId))
        }
        return nil
    }

    private var lines: some View {
        // each keeps its own distance from the next one or from Send, so
        // nothing to say takes no room
        VStack(alignment: .leading, spacing: 0) {
            if let standing {
                line(standing.words, standing.tone, more: standing.more)
            }
            // under its line, at the line's start: Send stays where it was
            if screen.isRefused, screen.sentBeforeAt != nil {
                KitButton(
                    action: KitAction(
                        label: sidecarText("mail_send_again_anyway"),
                        isEnabled: !screen.isSending && controller != nil
                    ) { controller?.sendAnyway() },
                    weight: .text
                )
            }
            if screen.isAgain, !screen.isOnApproval, !screen.isWaiting {
                line(sidecarText("burner_send_again_twice"), .caution)
            }
            ForEach((screen.to.entered + screen.cc.entered + screen.bcc.entered).filter(\.isBad)) { recipient in
                line(sidecarText("burner_bad_address", burnerAddress(recipient.address)), .danger)
            }
            if screen.hasTooMany {
                line(sidecarText("burner_too_many", screen.recipientMaxCount), .danger)
            }
            if screen.isTextFull {
                line(sidecarText("burner_text_full"), .danger)
            }
            if let words = ComposeWords.attach(screen, hasPickFailed: picks.hasFailed) {
                line(words, .danger)
            }
            if screen.canCopyFilesAgain {
                HStack(spacing: KitSpace.s) {
                    line(sidecarText("burner_files_not_copied"), .caution)
                    KitButton(
                        action: KitAction(label: String(localized: "Try again")) { controller?.copyFilesAgain() },
                        weight: .text
                    )
                }
            }
            if screen.files.contains(where: \.isMissing) {
                line(sidecarText("burner_attach_missing_help"), .caution)
            }
            ForEach(screen.lines) { met in
                let said = ComposeWords.line(met)
                line(said.words, said.tone)
            }
            if screen.isCheckFailed {
                HStack(spacing: KitSpace.s) {
                    line(
                        screen.isCheckRefused
                            ? sidecarText("burner_check_message_refused")
                            : sidecarText("burner_check_message_failed"),
                        screen.isCheckRefused ? .danger : .caution
                    )
                    KitButton(
                        action: KitAction(label: String(localized: "Try again")) { controller?.checkAgain() },
                        weight: .text
                    )
                }
            }
        }
    }

    private func line(_ words: String, _ tone: KitTone, more: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BurnerLine(text: words, tone: tone)
            if let more {
                BurnerLine(text: more)
            }
        }
        .padding(.bottom, KitSpace.s)
    }
}

/// What became of a message that went out: a row for each domain, and one for
/// the people of the network.
private struct ComposeSentLines: View {
    let sent: ComposeScreen.Sent
    let onRetry: () -> Void
    /// writes to the people of a domain again, once it is allowed
    let onWrite: (_ domain: String) -> Void

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: burnerOwn(MailWords.subject(sent.subject)),
                    supporting: sidecarText("burner_sent_from", burnerAddress(sent.from))
                )
            }
        }
        KitSection {
            switch sent.shown.body {
            case .content:
                if sent.domains.contains(where: \.canAllow) {
                    SidecarScreen(isPart: true, open: MailAllowedController.init) { allowed, controller in
                        ComposeRefusedLines(
                            domains: sent.domains, allowed: allowed ?? MailAllowedScreen(), controller: controller,
                            onWrite: onWrite
                        )
                    }
                } else {
                    KitRows(rows: sent.domains) { ComposeDomainLine(row: $0) }
                }
                // the Mac goes on in its menu bar, and asks before it quits
                #if os(iOS)
                if sent.keepsOpen {
                    KitNote(text: sidecarText("burner_send_keep_open"))
                        .padding(.top, KitSpace.s)
                }
                #endif
            case .skeleton:
                KitSkeleton(count: 2)
            default:
                KitMessage(
                    text: sidecarText("burner_outcomes_failed"),
                    action: KitAction(label: String(localized: "Try again"), run: onRetry),
                    isInCard: true
                )
            }
        }
        if sent.shown.body == .content, !sent.inside.isEmpty {
            KitSection {
                KitGroup {
                    ComposeOutcomeRow(
                        recipients: sent.inside,
                        lead: sidecarText("burner_inside"),
                        words: sent.isInsideDelivered
                            ? sidecarText("burner_inside_delivered") : sidecarText("burner_inside_unsure"),
                        tone: sent.isInsideDelivered ? .good : .neutral
                    )
                }
            }
        }
    }
}

private struct ComposeDomainLine: View {
    let row: ComposeScreen.SentDomain

    var body: some View {
        let said = ComposeWords.outcome(row)
        ComposeOutcomeRow(
            recipients: row.recipients.isEmpty ? [row.domain] : row.recipients,
            words: said.words,
            tone: said.tone,
            // the label stays with the message (DESIGN.md I-11)
            isReadable: row.isReadable
        )
    }
}

/// The domains of a message that wasn't sent to one whose mail server can't be
/// authenticated: there the person may allow it for some days, and then write
/// to its people again.
private struct ComposeRefusedLines: View {
    let domains: [ComposeScreen.SentDomain]
    let allowed: MailAllowedScreen
    let controller: MailAllowedController?
    let onWrite: (_ domain: String) -> Void

    /// the domain that the person is asked about, "" for none, and for how many
    /// days. They outlive the way to the approval and back
    @State private var asking = ""
    @State private var days = MailAllowedController.markedDays
    /// the domain that the days were chosen for
    @State private var daysDomain = ""

    /// None once the domain is allowed.
    private var asked: String? {
        domains.first { $0.canAllow && $0.domain == asking && !allowed.allows($0.domain) }?.domain
    }

    var body: some View {
        VStack(spacing: 0) {
            KitRows(rows: domains) { row in
                VStack(alignment: .leading, spacing: 0) {
                    ComposeDomainLine(row: row)
                    if row.canAllow {
                        MailAllowAct(
                            domain: row.domain,
                            isAllowed: allowed.allows(row.domain),
                            onAsk: { ask(row.domain) },
                            onWrite: { onWrite(row.domain) }
                        )
                        // under the words: a text button has room of its own at its sides
                        .padding(.leading, KitSpace.edge - KitSpace.s)
                        .padding(.bottom, KitSpace.xs)
                    }
                }
            }
        }
        // another controller knows nothing yet of the domain that is asked about
        .kitOnChange(of: controller.map { ObjectIdentifier($0) }) { _ in
            if !asking.isEmpty {
                controller?.ask(asking)
            }
        }
        .burnerSheet(asked, onClose: { asking = "" }) { domain in
            MailAllowSheet(domain: domain, screen: allowed, controller: controller, days: $days)
        }
    }

    private func ask(_ domain: String) {
        if domain != daysDomain {
            daysDomain = domain
            days = MailAllowedController.markedDays
        }
        asking = domain
        controller?.ask(domain)
    }
}

private struct ComposeOutcomeRow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let recipients: [String]
    var lead: String?
    let words: String
    let tone: KitTone
    var isReadable = false

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: recipients.map(burnerAddress).joined(separator: "\n"))
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            if let lead {
                BurnerLine(text: lead)
            }
            BurnerLine(text: words, tone: tone)
            if isReadable {
                BurnerLine(text: sidecarText("burner_outcome_readable"), tone: .caution)
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
