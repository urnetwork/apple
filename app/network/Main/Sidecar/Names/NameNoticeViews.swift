//
//  NameNoticeViews.swift
//  URnetwork
//
//  Somebody claims this network's name (DESIGN-UI N4): over Account's list and
//  on the page Name, with the sheets that pick a new name or object.
//

import SwiftUI
import URnetworkSdk

/// Over Account's first row, nothing at all while nobody claims the name.
struct NameNoticeBanner: View {
    @EnvironmentObject private var deviceManager: DeviceManager

    let open: () -> Void

    var body: some View {
        SidecarScreen(isPart: true, on: .signIn { NamePageController($0, isPage: false) }) { screen, controller in
            // a part of a page has to draw a view at all times
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: 0)
                    .accessibilityHidden(true)
                if let notice = screen?.notice {
                    KitAttention(
                        title: sidecarText("name_notice_title", NameWords.name(notice.name)),
                        message: NameWords.notice(notice).joined(separator: "\n"),
                        actions: [KitAction(label: String(localized: "Open"), run: open)]
                    )
                    .padding(.bottom, KitSpace.l)
                }
            }
            .kitOnChange(of: controller.map { ObjectIdentifier($0) }) { _ in follow(controller) }
            .onAppear { follow(controller) }
        }
    }

    private func follow(_ controller: NamePageController?) {
        controller?.whenRenamed { [weak deviceManager] in deviceManager?.takeNetworkName() }
    }
}

/// On the page: what happens and when, what stays, and what the person can do.
struct NameNoticeSection: View {
    let notice: NamePageScreen.Notice
    let controller: NamePageController?
    let isIdle: Bool
    let open: (NamesRoute) -> Void

    var body: some View {
        KitSection(title: sidecarText("name_notice_title", NameWords.name(notice.name))) {
            KitGroup {
                KitCardText(text: NameWords.notice(notice).joined(separator: "\n"), isLarge: true)
                if notice.canHandOver {
                    KitRow(
                        title: sidecarText("name_notice_pick"),
                        supporting: sidecarText("name_notice_pick_line", NameWords.name(notice.name)), end: .go(),
                        isEnabled: isIdle, isWhole: true, action: { controller?.openHandOver() }
                    )
                }
                if notice.canObject {
                    KitRow(
                        title: sidecarText("name_notice_object"), supporting: sidecarText("name_notice_object_line"),
                        end: .go(), isEnabled: isIdle, isWhole: true, action: { controller?.openObjection() }
                    )
                }
                if !notice.caseId.isEmpty {
                    KitRow(title: sidecarText("name_open_case"), end: .go()) { open(.nameCase(id: notice.caseId)) }
                }
            }
        }
        KitSection(title: sidecarText("name_notice_stays_title")) {
            KitGroup {
                KitCardText(text: NameWords.stays(notice).joined(separator: "\n"))
                NameAddressesRow(host: notice.addressHost, open: open)
            }
        }
    }
}

/// Another name, and the claimed one goes today. It can't be taken back.
struct NameHandOverSheet: View {
    let handOver: NamePageScreen.HandOver
    let error: String?
    let isSending: Bool
    let controller: NamePageController?

    @State private var newName: String

    init(handOver: NamePageScreen.HandOver, error: String?, isSending: Bool, controller: NamePageController?) {
        self.handOver = handOver
        self.error = error
        self.isSending = isSending
        self.controller = controller
        _newName = State(initialValue: handOver.newName)
    }

    var body: some View {
        KitSheet(heading: sidecarText("name_hand_over_title")) {
            KitSection {
                NameField(
                    label: sidecarText("name_hand_over_field"), text: $newName, kind: .name,
                    error: NameWords.error(handOver.nameErrorId), saysErrorAtOnce: true, isEnabled: !isSending
                )
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitNote(text: sidecarText("name_hand_over_now", NameWords.name(handOver.name)), tone: .caution)
                if let until = handOver.mailUntil {
                    KitNote(text: sidecarText("name_hand_over_mail", NameWords.day(until)))
                }
                if let error {
                    KitNote(text: error, tone: .caution)
                        .onAppear { KitAnnouncement.say(error) }
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeHandOver() },
                    primary: KitAction(
                        label: sidecarText("name_hand_over_send", NameWords.name(handOver.name)), isDanger: true,
                        isEnabled: handOver.canSend && !isSending && controller != nil
                    ) { controller?.send(handOver) },
                    isBusy: isSending
                )
            }
        }
        .onChange(of: newName) { controller?.setNewName($0) }
    }
}

/// The change stops, and a person decides. A text isn't needed.
struct NameObjectionSheet: View {
    let objection: NamePageScreen.Objection
    let error: String?
    let isSending: Bool
    let controller: NamePageController?

    @State private var text = ""
    @State private var links = ""
    @State private var isAccepted = false

    var body: some View {
        KitSheet(heading: sidecarText("name_object_title", NameWords.name(objection.name))) {
            KitPlainText(text: sidecarText("name_object_line"))
                .padding(.top, KitSpace.gap(.block))
            KitSection {
                NameField(
                    label: sidecarText("name_object_text"), text: $text, kind: .sentences, isEnabled: !isSending
                )
                NameLeftOver(count: objection.leftOver)
            }
            KitSection {
                NameField(
                    label: sidecarText("name_links"), text: $links, kind: .links, note: sidecarText("name_links_line"),
                    error: NameWords.error(objection.errorId), isEnabled: !isSending
                )
            }
            NameDisclosure(isAccepted: $isAccepted, isEnabled: !isSending)
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let error {
                    KitNote(text: error, tone: .caution)
                        .onAppear { KitAnnouncement.say(error) }
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeObjection() },
                    primary: KitAction(
                        label: sidecarText("name_object_send"),
                        isEnabled: objection.canSend && !isSending && controller != nil
                    ) { controller?.sendObjection() },
                    isBusy: isSending
                )
            }
        }
        .kitOnChange(of: text) { _ in changed() }
        .kitOnChange(of: links) { _ in changed() }
        .kitOnChange(of: isAccepted) { _ in changed() }
    }

    private func changed() {
        controller?.setObjection(text: text, links: links, isAccepted: isAccepted)
    }
}
