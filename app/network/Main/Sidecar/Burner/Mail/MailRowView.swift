//
//  MailRowView.swift
//  URnetwork
//
//  A message in a list, and the parts of it that the message's own page
//  draws too.
//

import SwiftUI
import URnetworkSdk

/// Who it says it is from, what it is about, how it starts, and one line of
/// what the receiver knows of it. A code in it copies on a tap.
struct MailRowView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let row: MailRow
    let day: String
    let isSelected: Bool
    let onOpen: () -> Void
    /// in Spam alone
    var onNotSpam: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: KitSpace.m) {
                    SenderCircle(initial: row.senderInitial, color: row.senderColor)
                    words
                }
                .padding(.horizontal, KitSpace.edge)
                .padding(.vertical, KitSpace.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(Text(verbatim: row.isUnread ? sidecarText("burner_unread_mark") : ""))
            if !row.code.isEmpty || onNotSpam != nil {
                HStack(spacing: KitSpace.s) {
                    if !row.code.isEmpty {
                        MailCode(code: row.code, text: row.codeText)
                    }
                    if let onNotSpam {
                        KitButton(action: KitAction(label: sidecarText("burner_not_spam"), run: onNotSpam), weight: .text)
                    }
                }
                .padding(.leading, KitSpace.edge + KitSpace.avatar + KitSpace.m)
                .padding(.trailing, KitSpace.edge)
                .padding(.bottom, KitSpace.s)
            }
        }
        .background(isSelected ? KitColor.selected : .clear)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: KitSpace.hairline) {
            HStack(spacing: KitSpace.s) {
                line(
                    MailWords.sender(name: row.senderName, address: row.senderAddress),
                    font: themeManager.currentTheme.kitBodyFont,
                    unreadFont: themeManager.currentTheme.kitBodyBoldFont,
                    isStrong: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                if row.isFlagged {
                    Image(systemName: "flag.fill")
                        .imageScale(.small)
                        .foregroundColor(KitTone.caution.markColor)
                        .accessibilityLabel(Text(verbatim: sidecarText("burner_flagged")))
                }
                if !row.unsubscribedRuleId.isEmpty {
                    // a rule left its list with it: that is what there is to
                    // know of it now
                    KitChip(text: sidecarText("burner_cleanup_unsubscribed"), tone: .good)
                } else if let date = row.date {
                    Text(verbatim: BurnerDay.time(date, day: day))
                        .font(themeManager.currentTheme.kitCaptionFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(1)
                }
                if row.isUnread {
                    Circle()
                        .fill(ThemePalette.accentDotColor)
                        .frame(width: KitSpace.dot, height: KitSpace.dot)
                        .accessibilityHidden(true)
                }
            }
            line(
                MailWords.subject(row.subject),
                font: themeManager.currentTheme.kitDetailFont,
                unreadFont: themeManager.currentTheme.kitDetailBoldFont,
                isStrong: true
            )
            if !row.snippet.isEmpty {
                line(row.snippet, font: themeManager.currentTheme.kitDetailFont, isStrong: false)
            }
            if let facts {
                Text(verbatim: facts.words)
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundColor(facts.tone.textColor)
                    .multilineTextAlignment(.leading)
            }
            if let rule = RuleWords.by(row.unsubscribedRuleId) {
                Text(verbatim: rule)
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    // an unread one is bold, and its snippet stays quiet
    private func line(_ text: String, font: Font, unreadFont: Font? = nil, isStrong: Bool) -> some View {
        Text(verbatim: text)
            .font(row.isUnread ? unreadFont ?? font : font)
            .foregroundColor(isStrong ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor)
            .lineLimit(1)
            .burnerDirection(of: text)
    }

    /// Why it is in Spam, the inbox it is in, what the receiver checked, and
    /// its files.
    private var facts: (words: String, tone: KitTone)? {
        let label = MailWords.label(row.label)
        let words = KitRules.facts([
            MailWords.spam(row.spamReason, percent: row.spamPercent, modelName: row.spamModelName),
            row.isSpamReported ? sidecarText("burner_spam_reported") : nil,
            row.inboxName.isEmpty ? nil : burnerAddress(row.inboxName),
            label?.words,
            row.attachmentCount == 0 ? nil : sidecarText("burner_attachments", row.attachmentCount),
        ])
        return words.map { ($0, row.spamReason.isEmpty ? label?.tone ?? .neutral : .danger) }
    }
}

/// The mail that the mailbox can't take in for now, over the list and apart
/// from it. This device has no such message yet, so none of it opens: each is
/// text, with no act. What is there already can be taken out.
struct MailWaiting: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let rows: [MailRow]
    let hasMore: Bool
    let onTakeout: () -> Void

    var body: some View {
        KitSection(title: sidecarText("burner_mail_waits")) {
            KitPlainText(text: sidecarText("burner_mail_waits_note"))
                .padding(.bottom, KitSpace.s)
            ForEach(rows) { row in
                message(row)
            }
            if hasMore {
                KitNote(text: sidecarText("burner_mail_waits_more"))
            }
            KitButton(action: KitAction(label: sidecarText("takeout_title"), run: onTakeout), weight: .text)
        }
    }

    private func message(_ row: MailRow) -> some View {
        HStack(alignment: .top, spacing: KitSpace.m) {
            SenderCircle(initial: row.senderInitial, color: row.senderColor)
            VStack(alignment: .leading, spacing: KitSpace.hairline) {
                HStack(spacing: KitSpace.s) {
                    line(
                        MailWords.sender(name: row.senderName, address: row.senderAddress),
                        font: themeManager.currentTheme.kitBodyFont
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let date = row.date {
                        Text(verbatim: BurnerDay.time(date, day: ""))
                            .font(themeManager.currentTheme.kitCaptionFont)
                            .lineLimit(1)
                    }
                }
                line(MailWords.subject(row.subject), font: themeManager.currentTheme.kitDetailFont)
                if let facts = MailWords.waiting(row) {
                    Text(verbatim: facts)
                        .font(themeManager.currentTheme.kitCaptionFont)
                }
            }
        }
        .foregroundColor(themeManager.currentTheme.textMutedColor)
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, font: Font) -> some View {
        Text(verbatim: text)
            .font(font)
            .lineLimit(1)
            .burnerDirection(of: text)
    }
}

/// A sender's initial, or a plain figure for one with no letter. The name
/// beside it says it.
struct SenderCircle: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let initial: String
    /// any whole number: it counts round the colors
    let color: Int

    var body: some View {
        let fills = ThemePalette.senderColors
        ZStack {
            Circle()
                .fill(fills[((color % fills.count) + fills.count) % fills.count])
            if initial.isEmpty {
                Image(systemName: "person")
            } else {
                Text(verbatim: initial)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .foregroundColor(ThemePalette.inkColor)
        .frame(width: KitSpace.avatar, height: KitSpace.avatar)
        .accessibilityHidden(true)
    }
}

/// A sign-in code, as a person reads it. A tap copies it, marked as a secret.
struct MailCode: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let code: String
    let text: String

    var body: some View {
        Button {
            KitCopy.copy(code, isSecret: true)
        } label: {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: burnerAddress(text))
                    .font(themeManager.currentTheme.kitCodeFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                Image(systemName: "doc.on.doc")
                    .imageScale(.small)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.xs)
            .background(KitTone.info.tint, in: RoundedRectangle(cornerRadius: KitRadius.small))
            .frame(minHeight: KitSpace.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .privacySensitive()
        .accessibilityLabel(Text(verbatim: sidecarText("burner_copy_code")))
        .accessibilityValue(Text(verbatim: text))
    }
}

/// How a message's facts are said.
enum MailWords {
    static func sender(name: String, address: String) -> String {
        if !name.isEmpty {
            return name
        }
        return address.isEmpty ? sidecarText("burner_no_sender") : burnerAddress(address)
    }

    static func subject(_ subject: String) -> String {
        subject.isEmpty ? sidecarText("burner_no_subject") : subject
    }

    /// The receiver's label in a word, with how much it says; nil where it
    /// gave none that this app knows.
    static func label(_ label: String) -> (words: String, tone: KitTone)? {
        switch label {
        case SdkSidecarMailLabelValidated:
            return (sidecarText("burner_label_validated"), .neutral)
        case SdkSidecarMailLabelMember:
            return (sidecarText("burner_label_member"), .neutral)
        case SdkSidecarMailLabelOpportunistic:
            return (sidecarText("burner_label_opportunistic"), .caution)
        default:
            return nil
        }
    }

    /// What is known of a message that can't come in yet: the inbox it is for,
    /// and its files.
    static func waiting(_ row: MailRow) -> String? {
        KitRules.facts([
            row.inboxName.isEmpty ? nil : burnerAddress(row.inboxName),
            row.attachmentCount == 0 ? nil : sidecarText("burner_attachments", row.attachmentCount),
        ])
    }

    /// Why a message can't be answered, nil for one that can.
    static func cannotReply(_ replyBlocked: String) -> String? {
        switch replyBlocked {
        case SdkSidecarMailReplyNoAddress: return sidecarText("burner_no_reply")
        case SdkSidecarMailReplyCategoryPaused: return sidecarText("burner_reply_category_paused")
        case SdkSidecarMailReplyCategoryEnded: return sidecarText("burner_reply_category_ended")
        default: return nil
        }
    }

    /// Why a message is in Spam, nil for one that isn't.
    static func spam(_ reason: String, percent: Int, modelName: String) -> String? {
        switch reason {
        case "":
            return nil
        case SdkSidecarMailSpamVerdict:
            return sidecarText("burner_spam_you")
        case SdkSidecarMailSpamSenderCheck:
            return sidecarText("burner_spam_sender")
        case SdkSidecarMailSpamModel:
            return modelName.isEmpty
                ? sidecarText("burner_spam_by_model_plain")
                : sidecarText("burner_spam_by_model", sidecarName(modelName))
        case SdkSidecarMailSpamFilter:
            return percent < 0
                ? sidecarText("burner_spam_filter_plain")
                : sidecarText("burner_spam_filter", (Double(percent) / 100).formatted(.percent))
        default:
            return sidecarText("burner_folder_spam")
        }
    }

    static func folder(_ folder: String) -> String {
        switch folder {
        case SdkSidecarMailFolderSent:
            return sidecarText("burner_folder_sent")
        case SdkSidecarMailFolderSpam:
            return sidecarText("burner_folder_spam")
        case SdkSidecarMailFolderArchive:
            return sidecarText("burner_folder_archive")
        case SdkSidecarMailFolderTrash:
            return sidecarText("burner_folder_trash")
        default:
            return sidecarText("burner_folder_inbox")
        }
    }

    /// What a notice says, the change first and then the report of it. None for
    /// one that has nothing to say.
    static func noticeLines(_ notice: MailNotice) -> [String] {
        [
            self.notice(notice),
            report(notice.reportState)
                // the button beside it needs its question where no other line stands
                ?? (notice.change == SdkSidecarMailActReport && notice.asksReport
                    ? reportQuestion(to: notice.reportTo) : nil),
        ].compactMap { $0 }
    }

    /// Whether a message is reported, by whom that tells.
    static func reportQuestion(to reportTo: String) -> String {
        reportTo == SdkSidecarMailReportToProvider
            ? sidecarText("burner_spam_report_ask_provider") : sidecarText("burner_spam_report_ask")
    }

    /// What became of a report, nil while there is none.
    static func report(_ state: String) -> String? {
        switch state {
        case SdkSidecarMailReportSending: return sidecarText("burner_spam_report_sending")
        case SdkSidecarMailReportSent: return sidecarText("burner_spam_reported")
        case SdkSidecarMailReportWaiting: return sidecarText("burner_spam_report_waiting")
        case SdkSidecarMailReportFailed: return sidecarText("burner_spam_report_failed")
        case SdkSidecarMailReportRefused: return sidecarText("burner_spam_report_refused")
        case SdkSidecarMailReportNobody: return sidecarText("burner_spam_report_nobody")
        default: return nil
        }
    }

    /// What a change's notice says, nil for a change that shows on the message
    /// itself.
    static func notice(_ notice: MailNotice) -> String? {
        switch notice.state {
        case SdkSidecarMailNoticeFailed:
            return notice.isUndo ? sidecarText("burner_undo_failed") : sidecarText("burner_change_failed")
        case SdkSidecarMailNoticeWaiting:
            return String(localized: "Waiting for approval")
        default:
            break
        }
        switch notice.change {
        case SdkSidecarMailChangeArchive:
            return sidecarText("burner_done_archived")
        case SdkSidecarMailChangeToInbox:
            return sidecarText("burner_done_inbox")
        case SdkSidecarMailChangeTrash:
            return sidecarText("burner_done_trash")
        case SdkSidecarMailChangePutBack:
            return sidecarText("burner_done_put_back")
        case SdkSidecarMailChangeSpam:
            return sidecarText("burner_done_spam")
        case SdkSidecarMailChangeNotSpam:
            return sidecarText("burner_done_not_spam")
        default:
            return nil
        }
    }
}
