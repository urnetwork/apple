//
//  ForwardingView.swift
//  URnetwork
//
//  Forwarding, from Mail tools (DESIGN-UI B18): copies of new mail go to one
//  address outside the network, which confirms it with a code that it was sent.
//

import SwiftUI
import URnetworkSdk

struct ForwardingView: View {
    var body: some View {
        SidecarScreen(open: ForwardingController.init) { screen, controller in
            ForwardingPage(screen: screen ?? ForwardingScreen(), controller: controller)
        }
    }
}

private struct ForwardingPage: View {
    /// What the person is asked about: both send copies out of the network.
    private enum Ask: String, Identifiable {
        case sendCode
        case save

        var id: String { rawValue }
    }

    let screen: ForwardingScreen
    let controller: ForwardingController?

    @State private var query = ""
    @State private var asked: Ask?

    private var said: String? { ForwardingWords.task(screen.task) }
    /// what a code came to stands at its field
    private var isAboutCode: Bool {
        [SdkSidecarMailForwardingTaskConfirm, SdkSidecarMailForwardingTaskDrop].contains(screen.taskKind)
            && !screen.codeTo.isEmpty
    }

    var body: some View {
        KitScreen(title: sidecarText("burner_forwarding")) {
            KitPageNote(sidecarText("burner_forwarding_line"))
            KitNote(text: sidecarText("burner_forwarding_spam"))
                .padding(.top, KitSpace.xs)
            KitRead(
                shown: screen.shown,
                words: burnerReadWords(screen.shown, empty: sidecarText("burner_unavailable")),
                skeletonCount: 3,
                onRetry: { controller?.retry() }
            ) {
                state
                if !screen.codeTo.isEmpty {
                    ForwardingCode(
                        screen: screen, said: isAboutCode ? said : nil, controller: controller
                    )
                    // another code is another form
                    .id(screen.codeTo)
                }
                form
                sources
            }
            .padding(.top, screen.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .sidecarSearch(query, in: controller) { controller?.search($0) }
        .kitFoot(isShown: screen.shown.body == .content) { foot }
        .burnerSheet(asked, onClose: { asked = nil }) { ask in
            SidecarQuestion(
                title: sidecarText(
                    "burner_forwarding_ask", burnerAddress(ask == .save ? screen.to : screen.address)
                ),
                message: sidecarText("burner_forwarding_ask_line"),
                confirm: KitAction(label: label(ask)) {
                    asked = nil
                    ask == .save ? controller?.save() : controller?.sendCode()
                },
                onCancel: { asked = nil }
            )
        }
        .kitOnChange(of: said ?? "") { words in
            if !words.isEmpty {
                KitAnnouncement.say(words)
            }
        }
    }

    @ViewBuilder
    private var state: some View {
        if let words = ForwardingWords.state(screen) {
            let isPaused = screen.stateId == SdkSidecarMailForwardingPaused
            KitSection {
                KitNote(text: words, tone: isPaused ? .caution : .neutral)
                if 0 < screen.limitCount {
                    KitNote(text: sidecarText(
                        "burner_forwarding_today", screen.todayCount.formatted(), screen.limitCount.formatted()
                    ))
                    .padding(.top, KitSpace.xs)
                }
                if 0 < screen.leftCount {
                    KitNote(text: sidecarText("burner_forwarding_left", screen.leftCount.formatted()), tone: .caution)
                        .padding(.top, KitSpace.xs)
                }
                KitButton(
                    action: KitAction(
                        label: sidecarText("burner_forwarding_turn_off"), isDanger: true,
                        isEnabled: screen.canTurnOff && controller != nil
                    ) { controller?.turnOff() },
                    weight: .text,
                    isBusy: screen.isRunning(SdkSidecarMailForwardingTaskTurnOff)
                )
            }
        }
    }

    private var form: some View {
        KitSection {
            BurnerEditField(
                label: sidecarText("burner_forwarding_address"), begins: screen.address, kind: .address,
                isEnabled: controller != nil && !screen.task.isRunning
            ) { controller?.edit(address: $0) }
                // filled again only where another address stands
                .id(screen.to)
            if screen.isAddressInvalid {
                BurnerLine(text: sidecarText("burner_forwarding_error_address"), tone: .caution)
                    .padding(.top, KitSpace.xs)
            }
        }
    }

    private var sources: some View {
        KitSection(title: sidecarText("burner_forwarding_sources")) {
            if screen.canSearch {
                KitSearch(text: $query, label: sidecarText("burner_search_title"))
                    .padding(.bottom, KitSpace.gap(.tight))
            }
            KitRows(rows: screen.sources.rows) { source in
                KitRow(
                    title: source.name.isEmpty ? burnerAddress(source.address) : sidecarName(source.name),
                    supporting: source.name.isEmpty ? nil : burnerAddress(source.address),
                    end: .toggle(isOn: source.isOn) { controller?.set(source, isOn: $0) },
                    isEnabled: controller != nil && !screen.task.isRunning,
                    isWhole: true
                )
            }
            BurnerMore(edges: screen.sources.edges, count: screen.sources.rows.count) { controller?.loadMore() }
        }
    }

    private var foot: some View {
        let ask = screen.canSave ? Ask.save : .sendCode
        return VStack(spacing: KitSpace.s) {
            if let said, !isAboutCode {
                BurnerLine(text: said, tone: .caution)
            }
            KitButton(
                action: KitAction(
                    label: label(ask), isEnabled: controller != nil && (screen.canSave || screen.canSendCode)
                ) { asked = ask },
                weight: .primary,
                isFullWidth: true,
                isBusy: screen.isRunning(SdkSidecarMailForwardingTaskSave)
                    || screen.isRunning(SdkSidecarMailForwardingTaskSendCode)
            )
        }
    }

    private func label(_ ask: Ask) -> String {
        ask == .save ? String(localized: "Save") : sidecarText("burner_forwarding_send_code")
    }
}

/// The code that the address was sent, which is in this field alone.
private struct ForwardingCode: View {
    let screen: ForwardingScreen
    let said: String?
    let controller: ForwardingController?

    @State private var code = ""

    private var canConfirm: Bool { screen.canConfirm && controller != nil && !code.isEmpty }

    var body: some View {
        KitSection {
            KitNote(text: sidecarText("burner_forwarding_code_sent", burnerAddress(screen.codeTo)))
                .padding(.bottom, KitSpace.s)
            BurnerField(
                label: sidecarText("burner_code"), text: $code, kind: .login,
                isEnabled: controller != nil && !screen.task.isRunning, onSubmit: confirm
            )
            .privacySensitive()
            if let said {
                BurnerLine(text: said, tone: .caution)
                    .padding(.top, KitSpace.xs)
                if screen.task.errorId == SdkSidecarMailErrorForwardCode {
                    BurnerLine(text: sidecarText("burner_forwarding_tries", screen.triesLeft.formatted()))
                }
            }
            KitButtonPair(
                secondary: KitAction(
                    label: sidecarText("burner_forwarding_drop_code"), isEnabled: screen.canConfirm && controller != nil
                ) { controller?.dropCode() },
                primary: KitAction(label: sidecarText("settings_confirm_do"), isEnabled: canConfirm, run: confirm),
                isBusy: screen.isRunning(SdkSidecarMailForwardingTaskConfirm)
            )
            .padding(.top, KitSpace.s)
        }
    }

    private func confirm() {
        if canConfirm {
            controller?.confirm(code)
        }
    }
}
