//
//  PublicNamesView.swift
//  URnetwork
//
//  Bridge > a computer > Public names: which of its ports have a public web
//  address, how each stands, and the end of one. A name is given by a person's
//  own tap and opens only after an approval, which this page never answers. One
//  at an address on the network's own domain has a page of its own, with the
//  records to set.
//

import SwiftUI
import URnetworkSdk

struct PublicNamesView: View {
    let deviceId: String
    /// the port whose sheet opens with the page, 0 for none
    let port: Int64
    let openApprovals: () -> Void
    /// the page of the network's own domains
    let openDomains: () -> Void

    /// the name on whose own page the sheet was opened, nil for the list
    @State private var formNameId: String?

    var body: some View {
        SidecarDetailScreen(
            open: { PublicNamesController($0, deviceId: deviceId, port: port) },
            // one that is taken off the list takes its page with it
            detailId: { screen, id in screen.names.first { $0.id == id && $0.own != nil }?.id }
        ) { held, controller, openName in
            let screen = held ?? PublicNamesScreen()
            PublicNamesPage(
                screen: screen,
                controller: controller,
                openName: { openName($0.id) },
                openApprovals: openApprovals,
                sheets: PublicNameSheets(
                    screen: screen, controller: controller, openDomains: openDomains, formNameId: $formNameId
                )
            )
        } detail: { screen, id, controller in
            if let name = screen.names.first(where: { $0.id == id }) {
                PublicOwnNamePage(
                    name: name,
                    canSignOut: PublicNamesWords.canSignOut(screen),
                    controller: controller,
                    openApprovals: openApprovals,
                    sheets: PublicNameSheets(
                        screen: screen, controller: controller, openDomains: openDomains, formNameId: $formNameId,
                        nameId: name.id
                    )
                )
            }
        }
    }
}

private struct PublicNamesPage: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarBesideId) private var besideId

    let screen: PublicNamesScreen
    let controller: PublicNamesController?
    let openName: (PublicNamesScreen.Name) -> Void
    let openApprovals: () -> Void
    let sheets: PublicNameSheets

    /// the name that the person is asked about, and what
    @State private var asked: PublicNameAsked?

    private var isRead: Bool { screen.shown.body == .content || screen.shown.body == .empty }

    var body: some View {
        KitScreen(title: sidecarText("publish_name_title")) {
            KitPageNote(screen.deviceName.isEmpty ? nil : sidecarName(screen.deviceName))
            if let unavailable = PublicNamesWords.unavailable(screen.unavailableId) {
                KitSection {
                    KitMessage(text: unavailable, isInCard: true)
                }
            } else {
                // what waits for a person's answer stands first
                ForEach(screen.names) { PublicNameWaiting(name: $0, openApprovals: openApprovals) }
                KitPageNote(PublicNamesWords.cloud(screen))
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
                                isSelected: name.id == besideId,
                                isWhole: true,
                                action: name.own == nil ? nil : { openName(name) }
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: screen.unavailableId.isEmpty && isRead) {
            KitButton(
                action: KitAction(label: sidecarText("publish_name_new"), isEnabled: controller != nil) {
                    sheets.openForm { $0.openForm() }
                },
                weight: .primary,
                isFullWidth: true
            )
        }
        .modifier(PublicNameSheetHost(sheets: sheets, asked: $asked))
    }

    /// A name of ours has its acts here, and one on an own domain on its page.
    private func end(of name: PublicNamesScreen.Name) -> KitEnd {
        if name.isWorking {
            return .busy
        }
        if name.own != nil {
            return .go()
        }
        let actions = sheets.actions(of: name, ask: { asked = $0 }, open: { openURL($0) })
        return actions.isEmpty
            ? .none : .menu(actions, label: "\(sidecarText("burner_more")), \(name.host)")
    }
}

/// A name that waits for a person's answer, which is given where every approval is.
struct PublicNameWaiting: View {
    let name: PublicNamesScreen.Name
    let openApprovals: () -> Void

    var body: some View {
        if name.stateId == SdkSidecarPublishNameStateAsking, !name.approvalId.isEmpty {
            KitSection {
                KitAttention(
                    title: sidecarText("publish_name_asking"),
                    message: sidecarAddress(name.host),
                    actions: [KitAction(label: sidecarText("bot_thr_review"), run: openApprovals)]
                )
            }
        }
    }
}

/// A name that the person is asked about, and what.
struct PublicNameAsked {
    let nameId: String
    let act: PublicNameAct
}

/// What the list and a name's own page do alike: the acts of a name, and the sheets
/// that they open. Each page asks its own question, and has the form that was opened
/// there: a page that is covered by another shows no sheet.
@MainActor
struct PublicNameSheets {
    let screen: PublicNamesScreen
    let controller: PublicNamesController?
    let openDomains: () -> Void
    @Binding var formNameId: String?
    /// whose page this is, nil for the list
    var nameId: String?

    /// The form, where this page is the one that opened it. The list has it once that
    /// page is gone.
    var form: PublicNamesScreen.Form? {
        let openedOn = screen.names.contains { $0.id == formNameId && $0.own != nil } ? formNameId : nil
        return openedOn == nameId ? screen.form : nil
    }

    func openForm(_ open: (PublicNamesController) -> Void) {
        formNameId = nameId
        controller.map(open)
    }

    func actions(
        of name: PublicNamesScreen.Name, ask: @escaping (PublicNameAsked) -> Void, open: @escaping (URL) -> Void
    ) -> [KitAction] {
        var actions: [KitAction] = []
        if let url = PublicNamesWords.address(name), let link = name.url {
            let isSecret = PublicNamesWords.isSecret(name)
            actions.append(KitAction(
                label: isSecret ? String(localized: "Copy link") : String(localized: "Copy address")
            ) { KitCopy.copy(link.text, isSecret: isSecret) })
            actions.append(KitAction(label: String(localized: "Open")) { open(url) })
        }
        if name.canNewLink {
            actions.append(KitAction(label: sidecarText("publish_name_new_link"), isEnabled: controller != nil) {
                ask(PublicNameAsked(nameId: name.id, act: .newLink))
            })
        }
        if name.canAgain {
            actions.append(KitAction(label: sidecarText("publish_name_again"), isEnabled: controller != nil) {
                openForm { $0.openAgain(name) }
            })
        }
        if name.canStop {
            actions.append(KitAction(
                label: sidecarText("publish_name_stop"), isDanger: true, isEnabled: controller != nil
            ) { ask(PublicNameAsked(nameId: name.id, act: .stop)) })
        }
        if name.canForget {
            actions.append(KitAction(label: sidecarText("publish_name_forget"), isEnabled: controller != nil) {
                controller?.forget(name)
            })
        }
        return actions
    }
}

struct PublicNameSheetHost: ViewModifier {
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

    let sheets: PublicNameSheets
    @Binding var asked: PublicNameAsked?

    private var sheet: Sheet? {
        if let asked, let name = sheets.screen.names.first(where: {
            $0.id == asked.nameId && asked.act.isOffered(for: $0)
        }) {
            return .question(name, asked.act)
        }
        return sheets.form.map(Sheet.form)
    }

    func body(content: Content) -> some View {
        content.sidecarSheet(sheet, id: \.id, onClose: { sheet.map(close) }) { sheet in
            switch sheet {
            case .form(let form):
                PublicNameSheet(
                    form: form, controller: sheets.controller,
                    canSignOut: PublicNamesWords.canSignOut(sheets.screen),
                    cloudNote: PublicNamesWords.cloud(sheets.screen), openDomains: sheets.openDomains
                )
            case .question(let name, let act):
                PublicNameQuestionSheet(name: name, act: act, controller: sheets.controller) { asked = nil }
            }
        }
    }

    private func close(_ sheet: Sheet) {
        switch sheet {
        case .form: sheets.controller?.closeForm()
        case .question: asked = nil
        }
    }
}
