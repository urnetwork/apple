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
            if let said = screen.flatMap({ RecordsWords.task($0.task, others: $0.others) }) {
                KitNote(text: said)
                    .padding(.top, KitSpace.gap(.tight))
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: RecordsWords.mail(screen),
                        supporting: screen.flatMap(RecordsWords.mailMore),
                        isWhole: true
                    )
                    if let screen {
                        if screen.canReceiveHere || screen.isReceivingHere {
                            receiveHere(screen)
                        } else {
                            here(screen)
                        }
                    }
                    KitRow(
                        title: sidecarText("burner_indexer"),
                        end: .go(screen.flatMap { $0.receiverName.isEmpty ? nil : $0.receiverName }),
                        action: { open(.indexer) }
                    )
                    if isMailOn {
                        KitRow(
                            title: sidecarText("burner_mail_tools"),
                            end: .go(),
                            action: { open(.mailTools(address: "", groupRepoId: "")) }
                        )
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
            #if os(macOS)
            MacLoginsSection(open: open)
            #endif
            MailAllowedSection(page: shown)
            if let screen, screen.canTurnOff || screen.isRunning(SdkSidecarMailRecordsActTurnOff) {
                KitSection {
                    KitGroup {
                        turnOff(screen)
                    }
                }
            }
        }
        .burnerFoot(isShown: screen.map(hasFoot) ?? false) {
            if let screen {
                foot(screen)
            }
        }
        .kitConfirmation($confirmation)
        // a question whose sentences are no longer true goes away unanswered
        .kitOnChange(of: screen?.asked) { _ in confirmation = nil }
        .sidecarSearch(query, in: controller) { controller?.searchDomains($0) }
    }

    private var isMailOn: Bool { screen?.mailState == SdkSidecarNetworkMailOn }

    /// Mail on this device alone, where it is on or the person turned it off.
    @ViewBuilder
    private func here(_ screen: RecordsScreen) -> some View {
        let isOn = screen.hereState == SdkSidecarMailHereOn
        if isOn || screen.hereState == SdkSidecarMailHereOff {
            KitRow(
                title: sidecarText("storage_on_this_device"),
                supporting: RecordsWords.here(screen),
                end: screen.isTurningHere ? .busy : .toggle(isOn: isOn) { isTurningOn in
                    if isTurningOn {
                        controller?.turnOnHere()
                    } else {
                        confirmation = KitConfirmation(
                            title: sidecarText("burner_mail_turn_off_here"),
                            message: RecordsWords.turnOffHereNote(screen.others),
                            action: KitAction(label: sidecarText("turn_off"), isDanger: true) {
                                controller?.turnOffHere()
                            }
                        )
                    }
                },
                isEnabled: screen.canTurnOffHere || screen.canTurnOnHere || screen.isTurningHere
            )
        }
    }

    /// In that switch's place, where the device that has the mail doesn't
    /// receive: the switch could only fail.
    private func receiveHere(_ screen: RecordsScreen) -> some View {
        let label = sidecarText("burner_mail_receive_here")
        return KitRow(
            title: label,
            supporting: screen.hereState == SdkSidecarMailHereOff ? RecordsWords.here(screen) : nil,
            end: screen.isReceivingHere ? .busy : .none,
            isWhole: true,
            action: screen.isReceivingHere ? nil : {
                confirmation = KitConfirmation(
                    title: label,
                    message: sidecarText("burner_mail_receive_here_ask"),
                    action: KitAction(label: label) { controller?.receiveHere() }
                )
            }
        )
    }

    /// Mail off for everybody in the network.
    private func turnOff(_ screen: RecordsScreen) -> some View {
        let label = sidecarText("burner_mail_turn_off_network")
        return KitRow(
            title: label,
            end: screen.isRunning(SdkSidecarMailRecordsActTurnOff) ? .busy : .act(KitAction(
                label: sidecarText("turn_off"), isDanger: true
            ) {
                confirmation = KitConfirmation(
                    title: sidecarText("burner_mail_turn_off_network_ask"),
                    message: RecordsWords.turnOffNote(screen.ownDomains),
                    action: KitAction(label: sidecarText("turn_off"), isDanger: true) { controller?.turnOff() }
                )
            }),
            titleLines: 2
        )
    }

    @ViewBuilder
    private func domains(_ screen: RecordsScreen) -> some View {
        if screen.canSearch {
            KitSearch(text: $query, label: sidecarText("burner_search_title"))
                .padding(.bottom, KitSpace.gap(.tight))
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

    private func hasFoot(_ screen: RecordsScreen) -> Bool {
        screen.canTurnOn || isTurningOn(screen) || screen.unfinished?.canStartAgain == true || screen.canCheck
    }

    private func isTurningOn(_ screen: RecordsScreen) -> Bool {
        screen.isRunning(SdkSidecarMailRecordsActTurnOn) || screen.isRunning(SdkSidecarMailRecordsActStartAgain)
    }

    @ViewBuilder
    private func foot(_ screen: RecordsScreen) -> some View {
        if let unfinished = screen.unfinished, unfinished.canStartAgain || isTurningOn(screen) {
            turnOn(
                screen,
                label: sidecarText("burner_records_start_again"),
                note: RecordsWords.unfinished(unfinished) + "\n\n" + sidecarText("burner_records_start_again_note")
            ) { controller?.startAgain(unfinished.id) }
        } else if screen.canTurnOn || isTurningOn(screen) {
            turnOn(
                screen,
                label: sidecarText(screen.isTurnedOff ? "burner_mail_turn_on_again" : "burner_records_enable"),
                note: screen.isTurnedOff
                    ? RecordsWords.turnOnAgainNote(screen.ownDomains)
                    : sidecarText("burner_records_enable_note"),
                run: Press.turnMailOn(acts: controller))
        } else {
            KitButton(
                action: KitAction(label: sidecarText("burner_records_check")) { controller?.checkNow() },
                isFullWidth: true,
                isBusy: screen.isChecking
            )
        }
    }

    private func turnOn(
        _ screen: RecordsScreen, label: String, note: String, run: @escaping () -> Void
    ) -> some View {
        KitButton(
            action: KitAction(label: label) {
                confirmation = KitConfirmation(title: label, message: note, action: KitAction(label: label, run: run))
            },
            weight: .primary,
            isFullWidth: true,
            isBusy: isTurningOn(screen)
        )
    }
}
