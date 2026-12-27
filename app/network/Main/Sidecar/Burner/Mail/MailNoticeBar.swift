//
//  MailNoticeBar.swift
//  URnetwork
//
//  What became of the person's last change to a message, with its undo, and of
//  their report of it, at the foot of the list or the message it was made in.
//

import SwiftUI
import URnetworkSdk

/// How long a notice shows.
struct MailNoticeSettings {
    var seconds: Double
    /// with a screen reader on, which reads it first and then reaches Undo
    var spokenSeconds: Double

    static func `default`() -> MailNoticeSettings {
        MailNoticeSettings(seconds: 6, spokenSeconds: 30)
    }
}

extension View {
    /// Shows `notice` at the page's foot for a while, then says it was seen.
    /// Before the first report it opens what one sends, and stays until that is
    /// closed. It stays while a report goes out, too.
    func mailNotice(
        _ notice: MailNotice?,
        onUndo: @escaping (MailNotice) -> Void,
        onDismiss: @escaping (MailNotice) -> Void,
        onReport: @escaping (MailNotice, Bool) -> Void
    ) -> some View {
        modifier(MailNoticeFoot(notice: notice, onUndo: onUndo, onDismiss: onDismiss, onReport: onReport))
    }
}

private struct MailNoticeFoot: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken

    let notice: MailNotice?
    let onUndo: (MailNotice) -> Void
    let onDismiss: (MailNotice) -> Void
    let onReport: (MailNotice, Bool) -> Void

    /// the notice whose question the person closed without an answer: its button
    /// opens it again
    @State private var closedNumber: Int64?

    private let settings = MailNoticeSettings.default()

    /// The one whose question is open.
    private var asking: MailNotice? {
        notice.flatMap {
            $0.asksReport && !$0.isReportNoticeSeen && $0.number != closedNumber ? $0 : nil
        }
    }

    private struct Wait: Equatable {
        let number: Int64?
        let isAsking: Bool
        let reportState: String
    }

    func body(content: Content) -> some View {
        let lines = notice.map(MailWords.noticeLines) ?? []
        content
            .burnerFoot(isShown: !lines.isEmpty) {
                if let notice, !lines.isEmpty {
                    // beside the words where all of it has the room, else under them
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: KitSpace.s) {
                            words(lines, of: notice)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            buttons(for: notice)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            words(lines, of: notice)
                            KitFlow(gap: KitSpace.s) { buttons(for: notice) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.vertical, KitSpace.xs)
                    .frame(minHeight: KitSpace.row)
                    .background(
                        themeManager.currentTheme.tintedBackgroundBase,
                        in: RoundedRectangle(cornerRadius: KitRadius.group)
                    )
                }
            }
            .burnerSheet(asking, onClose: { closedNumber = notice?.number }) { asked in
                SpamReportSheet(reportTo: asked.reportTo) { onReport(asked, $0) }
            }
            .task(id: Wait(
                number: notice?.number, isAsking: asking != nil, reportState: notice?.reportState ?? ""
            )) {
                guard let notice, asking == nil else { return }
                if !lines.isEmpty {
                    KitAnnouncement.say(lines.joined(separator: " "))
                    // its end says more
                    guard notice.reportState != SdkSidecarMailReportSending else { return }
                    let seconds = isSpoken ? settings.spokenSeconds : settings.seconds
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                }
                // one that says nothing is done with at once
                onDismiss(notice)
            }
    }

    private func words(_ lines: [String], of notice: MailNotice) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: lines[0])
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            if notice.isNotLearned {
                BurnerLine(text: sidecarText("burner_not_learned"))
            }
            ForEach(lines.dropFirst(), id: \.self) { BurnerLine(text: $0) }
        }
    }

    @ViewBuilder
    private func buttons(for notice: MailNotice) -> some View {
        if !notice.reportApprovalId.isEmpty {
            KitButton(
                action: KitAction(label: sidecarText("bot_thr_review")) { openApproval(notice) }, weight: .text
            )
        }
        if notice.asksReport {
            KitButton(
                action: KitAction(label: sidecarText("burner_spam_report_yes")) { report(notice) }, weight: .text
            )
        }
        if notice.canUndo {
            KitButton(action: KitAction(label: sidecarText("burner_undo")) { onUndo(notice) }, weight: .text)
        }
    }

    /// A yes counts only from somebody who could read what a report sends.
    private func report(_ notice: MailNotice) {
        if notice.isReportNoticeSeen {
            onReport(notice, true)
        } else {
            closedNumber = nil
        }
    }

    private func openApproval(_ notice: MailNotice) {
        deepLinkRouter.open(.place(.account([.sidecar(.approvals(.waiting(approvalId: notice.reportApprovalId)))])))
    }
}
