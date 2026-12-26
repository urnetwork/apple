//
//  PublicNamesView.swift
//  URnetwork
//
//  Bridge > a computer > Public names: which of its ports have a public web
//  address, how each stands, and the end of one. A name is given by a person's
//  own tap and opens only after an approval, which this page never answers.
//

import SwiftUI
import URnetworkSdk

struct PublicNamesView: View {
    let deviceId: String
    /// the port whose sheet opens with the page, 0 for none
    let port: Int64
    let openApprovals: () -> Void

    var body: some View {
        SidecarScreen(open: { PublicNamesController($0, deviceId: deviceId, port: port) }) { screen, controller in
            PublicNamesPage(
                screen: screen ?? PublicNamesScreen(), controller: controller, openApprovals: openApprovals
            )
        }
    }
}

private struct PublicNamesPage: View {
    @Environment(\.openURL) private var openURL

    let screen: PublicNamesScreen
    let controller: PublicNamesController?
    let openApprovals: () -> Void

    /// the name that the person is asked about, and what
    @State private var asked: (nameId: String, act: PublicNameAct)?

    private enum Sheet {
        case form(PublicNamesScreen.Form)
        case question(PublicNamesScreen.Name, PublicNameAct)

        var id: String {
            switch self {
            case .form: return "form"
            case .question(let name, let act): return "\(act):" + name.id
            }
        }
    }

    private var sheet: Sheet? {
        if let asked, let name = screen.names.first(where: { $0.id == asked.nameId && asked.act.isOffered(for: $0) }) {
            return .question(name, asked.act)
        }
        return screen.form.map(Sheet.form)
    }

    private var isRead: Bool { screen.shown.body == .content || screen.shown.body == .empty }

    var body: some View {
        KitScreen(title: sidecarText("publish_name_title")) {
            KitPageNote(screen.deviceName.isEmpty ? nil : sidecarName(screen.deviceName))
            if let unavailable = PublicNamesWords.unavailable(screen.unavailableId) {
                KitSection {
                    KitMessage(text: unavailable, isInCard: true)
                }
            } else {
                asking
                KitSection {
                    KitRead(
                        shown: screen.shown,
                        words: .page(
                            empty: sidecarText("publish_name_empty"),
                            failed: PublicNamesWords.failed(screen.shown, deviceName: screen.deviceName)
                        ),
                        isInCard: true,
                        onRetry: { controller?.refresh() }
                    ) {
                        KitRows(rows: screen.names) { name in
                            KitRow(
                                title: sidecarAddress(name.host),
                                supporting: KitRules.facts([
                                    PublicNamesWords.unsettled(name), PublicNamesWords.state(name),
                                    PublicNamesWords.facts(name), PublicNamesWords.link(name),
                                ]),
                                end: end(of: name),
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: screen.unavailableId.isEmpty && isRead) {
            KitButton(
                action: KitAction(label: sidecarText("publish_name_new"), isEnabled: controller != nil) {
                    controller?.openForm()
                },
                weight: .primary,
                isFullWidth: true
            )
        }
        .sidecarSheet(sheet, id: \.id, onClose: { sheet.map(close) }) { sheet in
            switch sheet {
            case .form(let form):
                PublicNameSheet(form: form, controller: controller)
            case .question(let name, let act):
                PublicNameQuestionSheet(name: name, act: act, controller: controller) { asked = nil }
            }
        }
    }

    private func close(_ sheet: Sheet) {
        switch sheet {
        case .form: controller?.closeForm()
        case .question: asked = nil
        }
    }

    /// What waits for a person's answer stands first, and is answered where
    /// every approval is.
    @ViewBuilder
    private var asking: some View {
        let waiting = screen.names.filter {
            $0.stateId == SdkSidecarPublishNameStateAsking && !$0.approvalId.isEmpty
        }
        ForEach(waiting) { name in
            KitSection {
                KitAttention(
                    title: sidecarText("publish_name_asking"),
                    message: sidecarAddress(name.host),
                    actions: [KitAction(label: sidecarText("bot_thr_review"), run: openApprovals)]
                )
            }
        }
    }

    private func end(of name: PublicNamesScreen.Name) -> KitEnd {
        if name.isWorking {
            return .busy
        }
        var actions: [KitAction] = []
        if let url = PublicNamesWords.address(name), let link = name.url {
            let isSecret = PublicNamesWords.isSecret(name)
            actions.append(KitAction(
                label: isSecret ? String(localized: "Copy link") : String(localized: "Copy address")
            ) { KitCopy.copy(link.text, isSecret: isSecret) })
            actions.append(KitAction(label: String(localized: "Open")) { openURL(url) })
        }
        if name.canNewLink {
            actions.append(KitAction(label: sidecarText("publish_name_new_link"), isEnabled: controller != nil) {
                asked = (name.id, .newLink)
            })
        }
        if name.canAgain {
            actions.append(KitAction(label: sidecarText("publish_name_again"), isEnabled: controller != nil) {
                controller?.openAgain(name)
            })
        }
        if name.canStop {
            actions.append(KitAction(
                label: sidecarText("publish_name_stop"), isDanger: true, isEnabled: controller != nil
            ) { asked = (name.id, .stop) })
        }
        if name.canForget {
            actions.append(KitAction(label: sidecarText("publish_name_forget"), isEnabled: controller != nil) {
                controller?.forget(name)
            })
        }
        return actions.isEmpty
            ? .none : .menu(actions, label: "\(sidecarText("burner_more")), \(name.host)")
    }
}
