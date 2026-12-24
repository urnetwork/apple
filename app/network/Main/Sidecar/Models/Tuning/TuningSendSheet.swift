//
//  TuningSendSheet.swift
//  URnetwork
//
//  Sends a tuning's result to support, with everything that is sent over the
//  button: the message as it goes, and the file, not a character changed. A
//  model's name that isn't on URnetwork's list may be the person's own word,
//  so it stands by itself and goes along only as they say so.
//

import SwiftUI
import URnetworkSdk

struct TuningSendSheet: View {
    @State private var isWhole = false

    let send: ModelTuningScreen.Send
    let screen: ModelTuningScreen
    let controller: ModelTuningController?
    /// where support's notice is read
    let openSupport: () -> Void

    private var isRead: Bool { send.shown.body == .content }

    var body: some View {
        KitSheet(heading: sidecarText("tuning_send_title"), request: AnyHashable([send.tuningId, send.digest])) {
            KitPageNote(sidecarText("tuning_send_line"))
            KitRead(
                shown: send.shown,
                words: .page(empty: sidecarText("tuning_send_unread"), failed: sidecarText("tuning_send_unread")),
                onRetry: { controller?.openSend(send.tuningId) }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if isRead {
                if !send.ownName.isEmpty {
                    KitSection(note: sidecarText("tuning_send_name_line")) {
                        KitGroup {
                            KitRow(
                                title: sidecarText("tuning_send_name"), supporting: sidecarName(send.ownName),
                                end: .toggle(isOn: send.isWithName) { controller?.setWithName($0) }
                            )
                        }
                    }
                }
                BotFormField(
                    label: sidecarText("tuning_send_message"), value: send.text.isEmpty ? send.message : send.text,
                    kind: .words
                ) { controller?.setSendText($0) }
                    // the message for them says the model's name or not
                    .id(send.message)
                    .padding(.top, KitSpace.gap(.block))
                all
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                refused
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeSend() },
                    primary: agree,
                    isBusy: screen.actId == SdkSidecarTuningActSend
                )
            }
        }
        .sidecarSheet(send.isSecretAsked ? send : nil, id: \.digest, onClose: keepEditing) { send in
            SidecarQuestion(
                title: sidecarText("support_secret_title"),
                message: sidecarText("support_secret_text"),
                confirm: KitAction(label: sidecarText("support_send_anyway"), isDanger: true) {
                    controller?.sendAnyway(send)
                },
                isBusy: screen.actId == SdkSidecarTuningActSend,
                onCancel: keepEditing
            )
        }
    }

    var agree: KitAction {
        KitAction(
            label: String(localized: "Send"), isEnabled: isRead && send.canSend && !screen.isActing, needsAll: true
        ) { controller?.send(send) }
    }

    /// The same words again take the question away.
    private func keepEditing() {
        controller?.setSendText(send.text)
    }

    /// The message as it goes, also while the field is empty, and the file.
    @ViewBuilder
    private var all: some View {
        let parts = Self.parts(of: send.fileText)
        KitSection(title: sidecarText("tuning_send_all")) {
            KitCode(text: send.sentMessage, isWords: true)
                .padding(.horizontal, KitSpace.edge)
            KitNote(text: sidecarAddress(send.fileName))
                .padding(.vertical, KitSpace.s)
            // a part at a time, as the file has a line for every run
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array((isWhole ? parts : Array(parts.prefix(1))).enumerated()), id: \.offset) { _, part in
                    KitCodeText(text: part)
                        .padding(.horizontal, KitSpace.edge)
                }
            }
            if !isWhole, 1 < parts.count {
                KitButton(action: KitAction(label: sidecarText("bot_agents_show_all")) { isWhole = true }, weight: .text)
                    .padding(.horizontal, KitSpace.s)
            }
        }
    }

    /// The file in pieces of whole lines, which joined with a line break are
    /// the file again.
    static func parts(of text: String, lineCount: Int = 24) -> [String] {
        guard !text.isEmpty else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return stride(from: 0, to: lines.count, by: lineCount).map {
            lines[$0..<min($0 + lineCount, lines.count)].joined(separator: "\n")
        }
    }

    // MARK: why it wasn't sent

    @ViewBuilder
    private var refused: some View {
        if send.isNoticeAsked {
            KitMessage(
                text: sidecarText("tuning_send_notice"),
                action: KitAction(label: sidecarText("support_read_more"), run: openSupport),
                isInCard: true
            )
        }
        if let words = Self.refusal(send) {
            KitNote(text: words, tone: .danger)
                .onAppear { KitAnnouncement.say(words) }
        } else if let failed = screen.failed, failed.actId == SdkSidecarTuningActSend {
            TuningFailedLine(failed: failed, isCharged: false, controller: controller)
        }
    }

    /// Support's own answer; the core's words for one that has none here.
    static func refusal(_ send: ModelTuningScreen.Send) -> String? {
        guard !send.refusalId.isEmpty || !send.refusalDetail.isEmpty else { return nil }
        let retry = send.retryAt.map {
            sidecarText("support_retry_at", $0.formatted(date: .omitted, time: .shortened))
        }
        return KitRules.facts([SupportWords.refusal(send.refusalId) ?? send.refusalDetail, retry])
    }
}
