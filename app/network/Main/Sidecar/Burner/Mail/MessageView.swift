//
//  MessageView.swift
//  URnetwork
//
//  A message (DESIGN-UI B12) and what came with it (B19). Nothing in it is
//  fetched before the person asks, and a link asks before it opens.
//

import SwiftUI
import URnetworkSdk

struct MessageView: View {
    @EnvironmentObject private var lists: MailLists

    let id: String
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { MessageController($0, id: id) }) { screen, controller in
            MessagePage(
                id: id,
                screen: screen,
                controller: controller,
                open: open,
                newer: neighbor(isOlder: false),
                older: neighbor(isOlder: true),
                // the list beside it shows what became of a change
                isNoticeHere: !(list.map(lists.isShown) ?? false)
            )
        }
    }

    /// the list it was opened from, nil where it came from a search
    private var list: BurnerRoute? {
        let path = open.navigator.path
        guard let origin = open.origin, let index = path.lastIndex(of: origin), 0 < index,
              path[index - 1].pane == .list else { return nil }
        return path[index - 1]
    }

    /// Shows the message beside this one in that list, in its place.
    private func neighbor(isOlder: Bool) -> (() -> Void)? {
        guard let list else { return nil }
        let next = lists.neighbor(of: id, in: list, isOlder: isOlder)
        return next.isEmpty ? nil : { open.navigator.open(.message(id: next), from: list) }
    }
}

private struct MessagePage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let id: String
    let screen: MessageScreen?
    let controller: MessageController?
    let open: SidecarOpen<BurnerRoute>
    let newer: (() -> Void)?
    let older: (() -> Void)?
    let isNoticeHere: Bool

    /// the address the person tapped, which opens only once they say so
    @State private var asked: BurnerLink?
    @State private var fileQuery = ""
    @State private var showsDetails = false
    /// the file the person tapped, by its number
    @State private var opened: Int?
    @State private var reported: NameReportSubject?
    @StateObject private var pictures = MailPictures()

    private var shown: KitShown { screen?.shown ?? .loading }

    private var message: MessageScreen.Message? {
        shown.body == .content ? screen?.message : nil
    }

    var body: some View {
        KitScreen(title: title, menu: menu) {
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_gone")),
                onRetry: { controller?.retry() }
            ) {
                if let screen, let message {
                    content(screen, message)
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .burnerFoot(isShown: message != nil && screen?.bar.isEmpty == false) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(screen?.bar ?? []) { act in
                    MessageBarButton(act: act.id) { perform(act) }
                }
            }
        }
        .mailNotice(
            isNoticeHere ? screen?.notice : nil,
            onUndo: { controller?.undo($0) },
            onDismiss: { controller?.dismiss($0) },
            onReport: { controller?.answerReport($0, $1) }
        )
        .burnerSheet(asked, onClose: { asked = nil }) { BurnerLinkSheet(link: $0) }
        .reportsName($reported)
        .sidecarSearch(fileQuery, in: controller) { controller?.searchFiles($0) }
        // it goes with the message, where that is erased
        .burnerSheet(openedFile, onClose: { opened = nil }) { file in
            MailFileSheet(
                file: file,
                read: { await controller?.file(file.number, of: id) ?? .failed },
                drop: { controller?.dropFile() }
            )
        }
        .onChange(of: message == nil) { isGone in
            if isGone {
                pictures.drop()
            }
        }
    }

    private var openedFile: MessageScreen.File? {
        guard let opened, message != nil else { return nil }
        return screen?.files.rows.first { $0.number == opened }
    }

    private var title: String {
        guard let message else { return "" }
        if !message.categoryName.isEmpty {
            return message.categoryName
        }
        // the name before the @ says which inbox it is in
        return burnerAddress(message.address.split(separator: "@").first.map { $0 + "@" } ?? "")
    }

    private var menu: [KitAction] {
        guard let screen, let message else { return [] }
        return [
            newer.map { KitAction(label: sidecarText("burner_newer"), systemImage: "chevron.up", run: $0) },
            older.map { KitAction(label: sidecarText("burner_older"), systemImage: "chevron.down", run: $0) },
            message.canBlockSender
                ? KitAction(label: sidecarText("burner_cleanup_sender")) { open(.blockSender(messageId: id)) }
                : nil,
        ].compactMap { $0 } + screen.menu.map { act in
            KitAction(label: MessageWords.act(act.id)) { perform(act) }
        } + [
            screen.showsText.map { isOn in
                KitAction(label: sidecarText("burner_show_as_text"), isOn: isOn) { controller?.showAsText(!isOn) }
            },
            // the network whose name the sender's address is under
            message.networkName.isEmpty ? nil : KitAction(label: sidecarText("name_report")) {
                reported = NameReportSubject(name: message.networkName, placeId: SdkSidecarNameReportPlaceMail)
            },
        ].compactMap { $0 }
    }

    /// An address to write to opens a message, which the person sends
    /// themselves. Every other one asks first.
    private func tapped(_ link: BurnerLink) {
        if link.url.isEmpty {
            open(.composeLink(messageId: id, number: link.number))
        } else {
            asked = link
        }
    }

    private func perform(_ act: MessageScreen.Act) {
        switch act.id {
        case SdkSidecarMailActReply:
            open(.reply(id: id))
        case SdkSidecarMailActForward:
            open(.forward(id: id))
        default:
            controller?.change(act.id)
            if act.leaves {
                open.close()
            }
        }
    }

    // MARK: the message

    @ViewBuilder
    private func content(_ screen: MessageScreen, _ message: MessageScreen.Message) -> some View {
        KitSection {
            Text(verbatim: MailWords.subject(message.subject))
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .textSelection(.enabled)
                .burnerDirection(of: MailWords.subject(message.subject))
                .accessibilityAddTraits(.isHeader)
        }
        KitSection {
            from(message)
        }
        standing(message)
        unsubscribe(screen)
        if let rule = RuleWords.by(screen.unsubscribedRuleId) {
            // what the rule did, and the way to undo it
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("burner_cleanup_unsubscribed"), supporting: rule, end: .go(), isWhole: true
                    ) { open(.blocked(filter: SdkSidecarMailBlockedFilterRule)) }
                }
            }
        }
        if !message.code.isEmpty {
            KitSection {
                MailCode(code: message.code, text: message.codeText)
            }
        }
        words(screen)
        files(screen)
        if let replies = replies(message) {
            KitNote(text: replies)
                .padding(.top, KitSpace.gap(.tight))
        }
        if !screen.headers.isEmpty {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("burner_details")) { showsDetails.toggle() },
                    weight: .text
                )
                if showsDetails {
                    KitCode(text: screen.headers)
                }
            }
        }
    }

    /// Who it says it is from with the address beside it, where it landed and
    /// when.
    private func from(_ message: MessageScreen.Message) -> some View {
        HStack(alignment: .top, spacing: KitSpace.m) {
            SenderCircle(initial: message.senderInitial, color: message.senderColor)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: MailWords.sender(name: message.senderName, address: message.senderAddress))
                    .font(themeManager.currentTheme.kitBodyFont)
                    .fontWeight(.bold)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .textSelection(.enabled)
                    .burnerDirection(of: message.senderName)
                // the name is the sender's own claim
                if !message.senderName.isEmpty, !message.senderAddress.isEmpty {
                    BurnerLine(text: burnerAddress(message.senderAddress))
                        .textSelection(.enabled)
                }
                BurnerLine(text: KitRules.facts([
                    sidecarText("burner_to", burnerAddress(message.address)),
                    message.date.map(burnerMoment),
                ]) ?? "")
                if !message.category.isEmpty {
                    KitButton(
                        action: KitAction(
                            label: message.categoryName.isEmpty ? burnerAddress(message.category) : message.categoryName
                        ) {
                            open(.category(label: message.category))
                        },
                        weight: .text
                    )
                }
            }
        }
    }

    /// Where it is when that isn't its inbox, and what the receiver checked,
    /// in the receiver's own words.
    @ViewBuilder
    private func standing(_ message: MessageScreen.Message) -> some View {
        if message.isInSpam || message.isInTrash {
            KitSection {
                KitGroup {
                    if message.isInSpam {
                        KitRow(
                            title: sidecarText("burner_in_spam"),
                            supporting: KitRules.facts([
                                MailWords.spam(
                                    message.spamReason, percent: message.spamPercent, modelName: message.spamModelName
                                ),
                                message.isSpamReported ? sidecarText("burner_spam_reported") : nil,
                            ])
                        )
                    }
                    if message.isInTrash {
                        KitRow(title: sidecarText("burner_in_trash"))
                    }
                }
            }
        }
        if !message.label.isEmpty || !message.labelStatement.isEmpty {
            KitSection {
                if let label = MailWords.label(message.label) {
                    BurnerLine(text: label.words, tone: label.tone)
                }
                if !message.labelStatement.isEmpty {
                    BurnerLine(text: message.labelStatement)
                        .textSelection(.enabled)
                }
            }
        }
    }

    /// Unsubscribe, for a list's message, and what became of it.
    @ViewBuilder
    private func unsubscribe(_ screen: MessageScreen) -> some View {
        if screen.unsubscribe != SdkSidecarMailUnsubscribeNone {
            let isSending = screen.unsubscribe == SdkSidecarMailUnsubscribeSending
            KitSection {
                if let words = MessageWords.unsubscribe(screen.unsubscribe, errorId: screen.unsubscribeErrorId) {
                    BurnerLine(text: words)
                        .padding(.bottom, KitSpace.gap(.tight))
                }
                if screen.canUnsubscribe || isSending {
                    KitButton(
                        action: KitAction(label: sidecarText("burner_mail_tools_unsubscribe")) {
                            controller?.unsubscribe()
                        },
                        isBusy: isSending
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func words(_ screen: MessageScreen) -> some View {
        webPictures(screen.webPictures)
        KitSection {
            if screen.sent.isEmpty {
                text(screen)
            } else {
                ForEach(MailBlockPlace.places(screen.sent, hasAskedForWeb: 0 < screen.webPictureLoad)) { place in
                    MailBlockView(
                        place: place,
                        pictures: pictures,
                        webLoad: screen.webPictureLoad,
                        readPicture: { await controller?.picture($0, of: id) ?? .failed },
                        onLink: tapped
                    )
                }
            }
            if let words = MessageWords.leftOut(screen.leftOut) {
                KitNote(text: words)
                    .padding(.top, KitSpace.m)
            }
        }
    }

    @ViewBuilder
    private func text(_ screen: MessageScreen) -> some View {
        if screen.blocks.isEmpty {
            KitNote(text: sidecarText("burner_no_text"))
        }
        ForEach(screen.blocks) { block in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(block.runs) { run in
                    MessageRunText(run: run, onLink: tapped)
                }
            }
            .padding(.top, block.id == screen.blocks.first?.id ? 0 : KitSpace.m)
        }
    }

    /// The pictures on the web, which nothing asks for until the person does,
    /// knowing what their sender learns.
    @ViewBuilder
    private func webPictures(_ state: String) -> some View {
        if let words = MessageWords.webPictures(state) {
            KitSection {
                KitNote(text: words)
                if state != SdkSidecarMailWebPicturesOff {
                    KitButton(
                        action: KitAction(
                            label: state == SdkSidecarMailWebPicturesFailed
                                ? String(localized: "Retry") : sidecarText("burner_load_images")
                        ) {
                            controller?.loadPictures()
                        },
                        weight: .text,
                        isBusy: state == SdkSidecarMailWebPicturesLoading
                    )
                }
            }
        }
    }

    /// What came with it (B19). A tap offers to save it or to open it.
    @ViewBuilder
    private func files(_ screen: MessageScreen) -> some View {
        if 0 < screen.fileCount {
            KitSection {
                KitNote(text: KitRules.facts([
                    sidecarText("burner_attachments", screen.fileCount),
                    burnerSize(screen.fileByteCount),
                ]) ?? "")
                    .padding(.bottom, KitSpace.gap(.tight))
                if screen.canSearchFiles {
                    KitSearch(text: $fileQuery, label: sidecarText("burner_search_title"))
                        .padding(.bottom, KitSpace.gap(.tight))
                }
                KitRows(rows: screen.files.rows) { file in
                    KitRow(
                        title: file.name.isEmpty ? sidecarText("burner_attachment") : burnerOwn(file.name),
                        supporting: KitRules.facts([file.format, burnerSize(file.byteCount)]),
                        end: file.canSave ? .go() : .none,
                        action: file.canSave ? { opened = file.number } : nil,
                        // the sheet says why
                        leading: { KitRowIcon(systemImage: file.isWarned ? "exclamationmark.triangle" : "paperclip") }
                    )
                }
                BurnerMore(edges: screen.files.edges, count: screen.files.rows.count) {
                    controller?.loadMoreFiles()
                }
            }
        }
    }

    private func replies(_ message: MessageScreen.Message) -> String? {
        if !message.replyFrom.isEmpty {
            return sidecarText("burner_replies_from", burnerAddress(message.replyFrom))
        }
        return message.replyBlocked == SdkSidecarMailReplyNoAddress ? sidecarText("burner_no_reply") : nil
    }
}

/// Lines of the sender's text that read one way.
private struct MessageRunText: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.layoutDirection) private var layoutDirection

    let run: MessageRun
    let onLink: (BurnerLink) -> Void

    var body: some View {
        MailLinkText(
            text: text,
            font: themeManager.currentTheme.kitBodyFont,
            color: themeManager.currentTheme.textColor,
            link: { index in
                guard run.parts.indices.contains(index) else { return nil }
                return BurnerLink(url: run.parts[index].url, host: run.parts[index].host)
            },
            onLink: onLink
        )
        .frame(
            maxWidth: .infinity,
            alignment: run.hasLetters || layoutDirection == .leftToRight ? .leading : .trailing
        )
        .environment(\.layoutDirection, run.direction.layout)
    }

    private var text: AttributedString {
        var text = AttributedString()
        for (index, part) in run.parts.enumerated() {
            var piece = AttributedString(part.text)
            if !part.url.isEmpty {
                MailLinkText.mark(&piece, index, color: themeManager.currentTheme.accentTextColor)
            }
            text.append(piece)
        }
        return text
    }
}

/// One thing to do with the message, in reach of the thumb.
private struct MessageBarButton: View {
    @EnvironmentObject private var themeManager: ThemeManager

    /// an SdkSidecarMailAct* or SdkSidecarMailChange* value
    let act: String
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            VStack(spacing: KitSpace.xs) {
                Image(systemName: MessageWords.icon(act))
                    .foregroundColor(act == SdkSidecarMailChangeTrash
                        ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textColor)
                Text(verbatim: MessageWords.act(act))
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: KitSpace.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum MessageWords {
    /// What the page doesn't show of the message, nil for nothing.
    static func leftOut(_ leftOut: String) -> String? {
        switch leftOut {
        case SdkSidecarMailLeftOutText:
            return sidecarText("burner_left_out_text")
        case SdkSidecarMailLeftOutEnd:
            return sidecarText("burner_left_out_end")
        case SdkSidecarMailLeftOutParts:
            return sidecarText("burner_left_out_parts")
        default:
            return nil
        }
    }

    /// What stands above it of its pictures on the web.
    static func webPictures(_ state: String) -> String? {
        switch state {
        case SdkSidecarMailWebPicturesOffered, SdkSidecarMailWebPicturesLoading:
            return sidecarText("burner_load_images_note")
        case SdkSidecarMailWebPicturesFailed:
            return sidecarText("burner_load_images_failed")
        case SdkSidecarMailWebPicturesOff:
            return sidecarText("burner_load_images_off")
        default:
            return nil
        }
    }

    /// What an act is called.
    static func act(_ act: String) -> String {
        switch act {
        case SdkSidecarMailActReply:
            return sidecarText("burner_reply")
        case SdkSidecarMailActForward:
            return sidecarText("burner_forward")
        case SdkSidecarMailChangeArchive:
            return sidecarText("burner_archive")
        case SdkSidecarMailChangeToInbox:
            return sidecarText("burner_move_inbox")
        case SdkSidecarMailChangeTrash:
            return String(localized: "Delete")
        case SdkSidecarMailChangePutBack:
            return sidecarText("burner_put_back")
        case SdkSidecarMailChangeNotSpam:
            return sidecarText("burner_not_spam")
        case SdkSidecarMailChangeSpam:
            return sidecarText("burner_mark_spam")
        case SdkSidecarMailChangeFlag:
            return sidecarText("burner_flag")
        case SdkSidecarMailChangeUnflag:
            return sidecarText("burner_unflag")
        default:
            return sidecarText("burner_mark_unread")
        }
    }

    static func icon(_ act: String) -> String {
        switch act {
        case SdkSidecarMailActReply:
            return "arrowshape.turn.up.left"
        case SdkSidecarMailActForward:
            return "arrowshape.turn.up.right"
        case SdkSidecarMailChangeArchive:
            return "archivebox"
        case SdkSidecarMailChangeTrash:
            return "trash"
        default:
            return "tray.and.arrow.down"
        }
    }

    /// What became of asking a list to stop, nil before it is asked.
    static func unsubscribe(_ state: String, errorId: String) -> String? {
        switch state {
        case SdkSidecarMailUnsubscribeNone, SdkSidecarMailUnsubscribeOffered, SdkSidecarMailUnsubscribeSending:
            return nil
        case SdkSidecarMailUnsubscribeSent:
            return sidecarText("burner_cleanup_sent")
        case SdkSidecarMailUnsubscribeQueued:
            return sidecarText("burner_cleanup_wait")
        case SdkSidecarMailUnsubscribeWaiting:
            return sidecarText("burner_waiting")
        case SdkSidecarMailUnsubscribeRefused:
            return sidecarText("burner_cleanup_refused")
        case SdkSidecarMailUnsubscribeUnknown:
            return sidecarText("burner_cleanup_timeout")
        default:
            break
        }
        switch errorId {
        case "MAIL_UNSUBSCRIBE_SIGNATURE":
            return sidecarText("burner_spam_sender")
        case "MAIL_UNSUBSCRIBE_EGRESS":
            return sidecarText("burner_cleanup_delivery")
        default:
            return sidecarText("burner_cleanup_unsafe")
        }
    }
}
