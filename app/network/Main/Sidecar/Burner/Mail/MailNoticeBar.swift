//
//  MailNoticeBar.swift
//  URnetwork
//
//  What became of the person's last change to a message, with its undo, at the
//  foot of the list or the message it was made in.
//

import SwiftUI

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
    func mailNotice(
        _ notice: MailNotice?,
        onUndo: @escaping (MailNotice) -> Void,
        onDismiss: @escaping (MailNotice) -> Void
    ) -> some View {
        modifier(MailNoticeFoot(notice: notice, onUndo: onUndo, onDismiss: onDismiss))
    }
}

private struct MailNoticeFoot: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken

    let notice: MailNotice?
    let onUndo: (MailNotice) -> Void
    let onDismiss: (MailNotice) -> Void

    private let settings = MailNoticeSettings.default()

    func body(content: Content) -> some View {
        let words = notice.flatMap(MailWords.notice)
        content
            .burnerFoot(isShown: words != nil) {
                if let notice, let words {
                    HStack(spacing: KitSpace.s) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: words)
                                .font(themeManager.currentTheme.kitBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            if notice.isNotLearned {
                                BurnerLine(text: sidecarText("burner_not_learned"))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if notice.canUndo {
                            KitButton(
                                action: KitAction(label: sidecarText("burner_undo")) { onUndo(notice) },
                                weight: .text
                            )
                        }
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
            .task(id: notice?.number) {
                guard let notice else { return }
                if let words {
                    KitAnnouncement.say(words)
                    let seconds = isSpoken ? settings.spokenSeconds : settings.seconds
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                }
                // one that says nothing is done with at once
                onDismiss(notice)
            }
    }
}
