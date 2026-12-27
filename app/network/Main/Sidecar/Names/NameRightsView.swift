//
//  NameRightsView.swift
//  URnetwork
//
//  Claim a name another way: by a mark, or because it is the person's own name.
//  A person reviews it, so nothing moves here.
//

import SwiftUI
import URnetworkSdk

struct NameRightsView: View {
    let open: (NamesRoute) -> Void

    var body: some View {
        SidecarScreen(pageId: "", on: .signIn(NameRightsController.init)) { screen, controller in
            NameRightsPage(screen: screen ?? NameRightsScreen(), controller: controller, open: open)
                // what was typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct NameRightsPage: View {
    let screen: NameRightsScreen
    let controller: NameRightsController?
    let open: (NamesRoute) -> Void

    @State private var fields = NameRightsFields()

    private var isEnabled: Bool { !screen.isSending && controller != nil }

    var body: some View {
        KitScreen(title: sidecarText("name_rights_title")) {
            if screen.isSent {
                sent
            } else {
                KitPageNote(sidecarText("name_rights_line"))
                form
            }
        }
        .kitFoot(isShown: !screen.isSent) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let error = NameWords.error(screen.errorId, retryAt: screen.retryAt) {
                    KitNote(text: error, tone: .caution)
                        .onAppear { KitAnnouncement.say(error) }
                }
                KitButton(
                    action: KitAction(
                        label: sidecarText("name_rights_send"), isEnabled: screen.canSend && isEnabled
                    ) { controller?.sendClaim() },
                    weight: .primary, isFullWidth: true, isBusy: screen.isSending
                )
            }
        }
        .onAppear { controller?.set(fields) }
        .onChange(of: fields) { controller?.set($0) }
    }

    private var sent: some View {
        KitSection {
            KitGroup {
                KitCardText(text: sidecarText("name_rights_sent"), isLarge: true)
                KitCardText(text: sidecarText("name_rights_sent_line"))
                if !screen.caseId.isEmpty {
                    KitRow(title: sidecarText("name_open_case"), end: .go()) { open(.nameCase(id: screen.caseId)) }
                }
            }
        }
        .onAppear { KitAnnouncement.say(sidecarText("name_rights_sent")) }
    }

    @ViewBuilder
    private var form: some View {
        KitSection {
            field(sidecarText("name_rights_name"), $fields.name, id: "name", kind: .name)
        }
        KitSection(title: sidecarText("name_rights_ground")) {
            KitGroup {
                ForEach(grounds, id: \.id) { ground in
                    KitRow(
                        title: ground.label, supporting: ground.line,
                        end: .choice(isChosen: ground.id == fields.groundId), isEnabled: isEnabled, isWhole: true,
                        action: { fields.groundId = ground.id }
                    )
                }
            }
        }
        if screen.showsMark {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    field(sidecarText("name_rights_mark"), $fields.mark, id: "mark")
                    if screen.showsNumber {
                        field(sidecarText("name_rights_office"), $fields.office, id: "mark_office")
                        field(sidecarText("name_rights_number"), $fields.number, id: "mark_number", kind: .name)
                    }
                }
            }
        }
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                field(sidecarText("name_rights_text"), $fields.text, id: "text", kind: .sentences)
                field(sidecarText("name_links"), $fields.links, id: "links", kind: .links, note: sidecarText("name_links_line"))
                KitNote(text: sidecarText("name_rights_no_domain"))
            }
        }
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                field(sidecarText("name_rights_claimant"), $fields.claimantName, id: "claimant_name")
                field(sidecarText("name_rights_represents"), $fields.represents, id: "represents")
                field(
                    sidecarText("name_rights_email"), $fields.email, id: "contact_email", kind: .email,
                    note: sidecarText("name_rights_email_line")
                )
                KitNote(text: sidecarText("name_rights_leave_out"))
            }
        }
        NameDisclosure(isAccepted: $fields.isAccepted, isEnabled: isEnabled)
    }

    private var grounds: [(id: String, label: String, line: String)] {
        [SdkSidecarNameGroundRegistered, SdkSidecarNameGroundUnregistered, SdkSidecarNameGroundLikeness]
            .compactMap { id in NameWords.ground(id).map { (id, $0.label, $0.line) } }
    }

    private func field(
        _ label: String, _ text: Binding<String>, id: String, kind: NameField.Kind = .words, note: String? = nil
    ) -> some View {
        NameField(
            label: label, text: text, kind: kind, note: note, error: screen.error(of: id),
            isEnabled: isEnabled
        )
    }
}
