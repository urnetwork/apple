//
//  PublicOwnNamePage.swift
//  URnetwork
//
//  One public name at an address on the network's own domain: what it waits for,
//  the DNS records to set, and the person's own tap that adds the address to the
//  network. The sdk has the order of these steps, and this page draws the one that
//  is there.
//

import SwiftUI
import URnetworkSdk

struct PublicOwnNamePage: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarSignIn) private var signIn

    let name: PublicNamesScreen.Name
    let isThisDevice: Bool
    let controller: PublicNamesController?
    let openApprovals: () -> Void
    let sheets: PublicNameSheets

    @State private var asked: PublicNameAsked?
    @State private var confirmation: KitConfirmation?
    @State private var isRecordsOpen = false

    var body: some View {
        KitScreen(
            title: sidecarAddress(name.host),
            menu: name.isWorking ? [] : sheets.actions(of: name, ask: { asked = $0 }, open: { openURL($0) })
        ) {
            PublicNameWaiting(name: name, openApprovals: openApprovals)
            if let own = name.own {
                state(own)
                allow(own)
                records(own)
            }
            KitPageNote(PublicNamesWords.link(name))
            KitPageNote(PublicNamesWords.facts(name))
        }
        .modifier(PublicNameSheetHost(sheets: sheets, asked: $asked))
        .kitConfirmation($confirmation)
    }

    /// Where it stands, why that takes longer, and what the last press came to.
    private func state(_ own: PublicNamesScreen.Own) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: PublicNamesWords.state(name) ?? sidecarAddress(name.host),
                    supporting: own.checkedAt.map { sidecarText("burner_records_checked", sidecarWhen($0)) },
                    end: end(own),
                    isWhole: true
                )
            }
            if let role = PublicNamesWords.needsRole(own) {
                KitNote(text: role)
            }
            if let problem = PublicNamesWords.problem(own) {
                KitNote(text: problem, tone: .caution)
            }
            if let unsettled = PublicNamesWords.unsettled(name) {
                KitNote(text: unsettled, tone: .caution)
                    .onAppear { KitAnnouncement.say(unsettled) }
                if name.errorId == SdkSidecarPublishNameErrorSignIn, !isThisDevice, let signIn {
                    KitButton(
                        action: KitAction(label: String(localized: "Sign in")) { confirmation = signIn.again },
                        weight: .text
                    )
                }
            }
            if name.stateId != SdkSidecarPublishNameStateEnded, !own.alsoHost.isEmpty {
                KitNote(text: sidecarText("publish_name_also", sidecarAddress(own.alsoHost)))
            }
        }
    }

    private func end(_ own: PublicNamesScreen.Own) -> KitEnd {
        if name.isWorking {
            return .busy
        }
        guard own.canCheck else { return .none }
        return .act(KitAction(label: sidecarText("burner_records_check"), isEnabled: controller != nil) {
            controller?.checkRecords(name)
        })
    }

    /// The press accepts what stands right over it, so that is never folded away.
    @ViewBuilder
    private func allow(_ own: PublicNamesScreen.Own) -> some View {
        if own.canAllow {
            KitSection {
                if let caution = PublicNamesWords.allowing(name) {
                    KitNote(text: caution, tone: .caution)
                }
                KitButton(
                    action: KitAction(
                        label: sidecarText("publish_name_own_allow"), isEnabled: controller != nil && !name.isWorking
                    ) { controller?.allowHost(name) },
                    weight: .primary,
                    isFullWidth: true
                )
            }
        }
    }

    /// Whole while there is something to set, and else folded away.
    @ViewBuilder
    private func records(_ own: PublicNamesScreen.Own) -> some View {
        if own.records.isEmpty {
            EmptyView()
        } else if PublicNamesWords.showsRecords(own) {
            KitSectionTitle(text: sidecarText("publish_name_way"))
                .padding(.top, KitSpace.gap(.block))
            each(own.records)
        } else {
            KitFold(title: sidecarText("publish_name_way"), isOpen: $isRecordsOpen) {
                each(own.records)
            }
        }
    }

    private func each(_ records: [PublicNamesScreen.Record]) -> some View {
        ForEach(records) { PublicNameRecordCard(record: $0) }
    }
}

/// One DNS record, whose name and value are copied each by itself, exactly.
private struct PublicNameRecordCard: View {
    let record: PublicNamesScreen.Record

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitGroup {
                KitRow(
                    title: record.type,
                    supporting: PublicNamesWords.use(record),
                    end: record.isFound ? .status(.good, sidecarText("burner_cleanup_verified")) : .none,
                    isWhole: true
                )
            }
            part(record.name)
            part(record.value)
        }
        .padding(.top, KitSpace.gap(.tight))
    }

    @ViewBuilder
    private func part(_ text: String) -> some View {
        KitCode(text: text)
        KitButton(action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(text) }, weight: .text)
            // which of the two
            .accessibilityHint(Text(verbatim: text))
    }
}
