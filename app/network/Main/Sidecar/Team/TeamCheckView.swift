//
//  TeamCheckView.swift
//  URnetwork
//
//  "Can this role reach that?" (DESIGN-UI TM7): a role or a device, a device
//  to reach and a port, answered by the policy that this device last checked,
//  with the rule that the answer stands on.
//

import SwiftUI
import URnetworkSdk

struct TeamCheckPage: View {
    private enum Choosing: String {
        case asker, host
    }

    let screen: TeamRulesScreen
    let controller: TeamRulesController?

    @State private var port = ""
    /// what is wrong with a port shows once the person left the field
    @State private var isPortLeft = false
    @State private var choosing: Choosing?

    private var check: TeamRulesScreen.Check { screen.check }
    private var isChecking: Bool { check.stateId == SdkSidecarTeamAccessCheckChecking }
    private var isPortWrong: Bool { isPortLeft && !port.isEmpty && TeamRulesWords.port(port) == nil }

    var body: some View {
        KitScreen(title: sidecarText("team_rules_check")) {
            KitPageNote(sidecarText("team_rules_check_about"))
            KitSection {
                KitGroup {
                    choice("team_rules_check_who", check.asker) { choosing = .asker }
                    choice("team_rules_check_host", check.host) { choosing = .host }
                }
            }
            if let asker = check.asker, asker.id == check.host?.id {
                KitPageNote(sidecarText("team_rules_check_same"))
            }
            KitSection(title: sidecarText("team_rules_protocol")) {
                KitChoice(
                    label: sidecarText("team_rules_protocol"),
                    // names of protocols, the same in every language
                    options: [
                        KitOption(id: SdkSidecarTeamAccessTcp, label: "TCP"),
                        KitOption(id: SdkSidecarTeamAccessUdp, label: "UDP"),
                    ],
                    selected: check.protocolId,
                    onSelect: { controller?.choose(protocolId: $0) }
                )
            }
            KitSection {
                TeamField(
                    label: sidecarText("approval_field_port"),
                    text: $port,
                    kind: .number,
                    error: isPortWrong ? String(localized: "Enter a port from 1 to 65535.") : nil,
                    onSubmit: ask,
                    onLeave: { isPortLeft = true }
                )
            }
            answer
        }
        .kitFoot {
            TeamFoot(
                note: check.stateId == SdkSidecarTeamAccessCheckFailed ? sidecarText("team_rules_check_failed") : nil,
                action: KitAction(
                    label: sidecarText("team_rules_check_run"),
                    isEnabled: check.canCheck && controller != nil,
                    run: ask
                ),
                isBusy: isChecking
            )
        }
        .privacySensitive()
        .onAppear {
            // the page is built anew in another column, and the question stands
            if port.isEmpty, let asked = check.port {
                port = "\(asked)"
            }
        }
        .onChange(of: port) { port in
            let next = TeamRulesWords.port(port)
            if next != check.port {
                controller?.choose(port: next)
            }
        }
        .onChange(of: check.answer.map(TeamRulesWords.answer)) { answer in
            if let answer {
                KitAnnouncement.say(answer)
            }
        }
        .sidecarSheet(choosing, id: \.rawValue, onClose: endChoice) { sheet($0) }
    }

    private func ask() {
        isPortLeft = true
        if check.canCheck {
            controller?.check()
        }
    }

    private func choice(
        _ title: String, _ chosen: TeamRulesScreen.Choice?, choose: @escaping () -> Void
    ) -> some View {
        KitRow(
            title: sidecarText(title),
            end: .go(chosen.map(TeamRulesWords.title) ?? sidecarText("cloud_choose")),
            isEnabled: controller != nil,
            action: choose
        )
    }

    @ViewBuilder
    private func sheet(_ choosing: Choosing) -> some View {
        switch choosing {
        case .asker:
            TeamChoiceSheet(
                heading: sidecarText("team_rules_check_who"),
                search: sidecarText("team_rules_check_search"),
                choices: check.askers,
                chosenId: check.asker?.id,
                onSearch: { controller?.search(askers: $0) },
                onChoose: { choice in
                    choice.map { controller?.choose(asker: $0) }
                    endChoice()
                },
                onCancel: endChoice
            )
        case .host:
            TeamChoiceSheet(
                heading: sidecarText("team_rules_check_host"),
                search: sidecarText("bridge_search_devices"),
                choices: check.hosts,
                chosenId: check.host?.id,
                onSearch: { controller?.search(hosts: $0) },
                onChoose: { choice in
                    choice.map { controller?.choose(host: $0) }
                    endChoice()
                },
                onCancel: endChoice
            )
        }
    }

    /// The next choice starts from all of them.
    private func endChoice() {
        if choosing == .asker {
            controller?.search(askers: "")
        } else if choosing == .host {
            controller?.search(hosts: "")
        }
        choosing = nil
    }

    @ViewBuilder
    private var answer: some View {
        if let answer = check.answer {
            KitSection(title: TeamRulesWords.answer(answer)) {
                if let reason = TeamRulesWords.reason(answer) {
                    KitPlainText(text: reason)
                }
            }
            if let state = TeamRulesWords.device(answer.reasonId),
               let device = answer.isOfHost ? check.host : check.asker {
                KitSection {
                    KitGroup { KitFacts(facts: [KitFact(label: TeamRulesWords.title(device), value: state)]) }
                }
            }
            if let rule = answer.rule {
                KitSection(title: rule.title) {
                    KitGroup { KitFacts(facts: rule.facts) }
                }
            }
            KitPageNote(TeamRulesWords.about(check.asker))
            KitPageNote(answer.signedAt.map { sidecarText("go_app_last_seen", sidecarWhen($0)) })
        }
    }
}
