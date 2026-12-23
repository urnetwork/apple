//
//  RecordsView.swift
//  URnetwork
//
//  Burner settings (DESIGN-UI B21): whether the mail is on, where it is, the
//  mail tools, and the mail records of each domain with what it needs.
//

import SwiftUI
import URnetworkSdk

struct RecordsView: View {
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { RecordsController($0) }) { screen, controller in
            RecordsPage(screen: screen, controller: controller, open: open)
        }
    }
}

private struct RecordsPage: View {
    let screen: RecordsScreen?
    let controller: RecordsController?
    let open: SidecarOpen<BurnerRoute>

    @State private var confirmation: KitConfirmation?
    @State private var query = ""

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("burner_settings")) {
            if let said = screen.flatMap({ RecordsWords.task($0.task) }) {
                KitNote(text: said)
                    .padding(.top, KitSpace.gap(.tight))
            }
            KitSection {
                KitGroup {
                    KitRow(title: mail)
                    KitRow(
                        title: sidecarText("burner_indexer"),
                        end: .go(screen.flatMap { $0.receiverName.isEmpty ? nil : $0.receiverName }),
                        action: { open(.indexer) }
                    )
                    .kitSegment(isMailOn ? .middle : .last)
                    if isMailOn {
                        KitRow(
                            title: sidecarText("burner_mail_tools"),
                            end: .go(),
                            action: { open(.mailTools(address: "", groupRepoId: "")) }
                        )
                        .kitSegment(.last)
                    }
                }
            }
            KitSection(title: sidecarText("burner_records_title")) {
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_records_empty")),
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        domains(screen)
                    }
                }
            }
        }
        .burnerFoot(isShown: screen.map { $0.canTurnOn || $0.canCheck } ?? false) {
            if let screen {
                foot(screen)
            }
        }
        .kitConfirmation($confirmation)
    }

    private var isMailOn: Bool { screen?.mailState == SdkSidecarNetworkMailOn }

    private var mail: String {
        switch screen?.mailState {
        case SdkSidecarNetworkMailOn:
            return sidecarText("burner_records_on")
        case SdkSidecarNetworkMailOff:
            return sidecarText("burner_mail_off")
        case SdkSidecarNetworkMailUnknown:
            return sidecarText("burner_unavailable")
        default:
            return sidecarText("burner_records_checking")
        }
    }

    @ViewBuilder
    private func domains(_ screen: RecordsScreen) -> some View {
        if screen.canSearch {
            KitSearch(text: $query, label: sidecarText("burner_search_title"))
                .padding(.bottom, KitSpace.gap(.tight))
                .onChange(of: query) { controller?.searchDomains($0) }
        }
        KitRows(rows: screen.domains.rows) { domain in
            KitRow(
                title: burnerAddress(domain.id),
                supporting: KitRules.facts([RecordsWords.prompt(domain), RecordsWords.checked(domain)]),
                end: .go(),
                action: { open(.recordsDomain(domain: domain.id)) }
            )
        }
        BurnerMore(edges: screen.domains.edges, count: screen.domains.rows.count) {
            controller?.loadMoreDomains()
        }
    }

    @ViewBuilder
    private func foot(_ screen: RecordsScreen) -> some View {
        if screen.canTurnOn {
            let label = sidecarText("burner_records_enable")
            KitButton(
                action: KitAction(label: label) {
                    confirmation = KitConfirmation(
                        title: label,
                        message: sidecarText("burner_records_enable_note"),
                        action: KitAction(label: label) { controller?.turnOn() }
                    )
                },
                weight: .primary,
                isFullWidth: true,
                isBusy: screen.isRunning(SdkSidecarMailRecordsActTurnOn)
            )
        } else {
            KitButton(
                action: KitAction(label: sidecarText("burner_records_check")) { controller?.checkNow() },
                isFullWidth: true,
                isBusy: screen.isChecking
            )
        }
    }
}
