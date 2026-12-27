//
//  BridgeEnclave.swift
//  URnetwork
//
//  New enclave under Bridge's list, and on a device's page its enclave and its
//  harnesses (DESIGN-UI D-UI-163, BR1 and BR2).
//

import SwiftUI
import URnetworkSdk

/// The button, with all that one tap spends under it where one tap is enough.
/// None of it is ever cut.
struct BridgeNewEnclaveFoot: View {
    let new: BridgeScreen.NewEnclave
    let controller: BridgeController?

    private var isWaiting: Bool { new.stateId == SdkSidecarBridgeMakeWaiting }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitButton(
                action: KitAction(
                    label: sidecarText("bridge_new_enclave"), isEnabled: !isWaiting && controller != nil
                ) { controller?.make(new) },
                weight: .secondary,
                isFullWidth: true,
                isBusy: new.stateId == SdkSidecarBridgeMakeConfirming
            )
            if isWaiting {
                KitNote(text: sidecarText("bridge_enclave_waits"))
                KitButton(
                    action: KitAction(label: String(localized: "Cancel")) { controller?.cancelEnclave() },
                    weight: .text
                )
            } else if new.stateId == SdkSidecarBridgeMakeFailed {
                KitNote(text: sidecarText("compute_launch_failed"))
                    .onAppear { KitAnnouncement.say(sidecarText("compute_launch_failed")) }
            }
            if new.isOneTap {
                KitPillLine(
                    words: KitRules.facts([
                        new.machine.isEmpty ? nil : new.machine,
                        new.sellerName.isEmpty ? nil : sidecarName(new.sellerName),
                    ]),
                    pill: ModelTierWords.pill(new.tierId),
                    after: ComputePlanWords.hour(new.hourNanoUsd)
                )
                if 0 < new.monthNanoUsd {
                    KitNote(text: sidecarText("bridge_enclave_month", ComputePlanWords.money(new.monthNanoUsd)))
                }
                if let holder = BridgeWords.holder(new.holderId) {
                    KitNote(text: holder)
                }
            }
        }
    }
}

/// How the enclave stands, with Stop, its machine, who sells it, what an hour
/// costs, its internet access and whether its agents use the person's provider
/// keys, and at the end, by itself, its deletion.
struct BridgeEnclaveSection: View {
    let enclave: BridgeScreen.Enclave
    let internet: BridgeInternetChange?
    let providerKeys: BridgeProviderKeysChange?
    let onStop: () -> Void
    let onDelete: () -> Void

    var body: some View {
        KitSection(title: sidecarText("bridge_enclave"), note: BridgeWords.holder(enclave.holderId)) {
            KitGroup {
                KitRow(
                    title: BridgeWords.enclave(enclave.stateId)?.words ?? sidecarText("bridge_enclave"),
                    supporting: KitRules.facts([
                        enclave.isTierOff ? sidecarText("model_tiers_enclave_off") : nil,
                        enclave.stopStepId == SdkSidecarBridgeStepFailed ? sidecarText("something_went_wrong") : nil,
                    ]),
                    end: end,
                    isWhole: true
                )
                KitFacts(facts: BridgeWords.details(of: enclave))
                if let internet = enclave.internet {
                    BridgeInternetRow(internet: internet, change: self.internet, enclave: enclave)
                }
                if let keys = enclave.providerKeys {
                    BridgeProviderKeysRow(keys: keys, change: providerKeys, enclave: enclave)
                }
                if let deletion = BridgeWords.deletion(of: enclave) {
                    KitRow(
                        title: sidecarText("bridge_enclave_delete"),
                        supporting: deletion.line,
                        end: deletion.isBusy ? .busy : .none,
                        isEnabled: deletion.isBusy || enclave.canDelete,
                        isWhole: true,
                        isDanger: true,
                        action: deletion.isBusy ? nil : onDelete
                    )
                }
            }
        }
        .kitOnChange(of: BridgeWords.deletion(of: enclave)?.line ?? "") { KitAnnouncement.say($0) }
    }

    private var end: KitEnd {
        if enclave.stopStepId == SdkSidecarBridgeStepWorking {
            return .busy
        }
        return enclave.canStop
            ? .act(KitAction(label: sidecarText("bridge_enclave_stop"), isDanger: true, run: onStop)) : .none
    }
}

/// The harnesses of the open device, each with its state. One that can be
/// opened opens in the Bot; one with several sessions shows them first.
struct BridgeHarnessesSection: View {
    let harnesses: [BridgeScreen.Harness]
    let onOpen: (BridgeScreen.Harness) -> Void

    @State private var openKey = ""

    var body: some View {
        Group {
            if !harnesses.isEmpty {
                KitSection(title: sidecarText("bot_harnesses_title")) {
                    KitRows(rows: harnesses) { row($0, title: BridgeWords.name(of: $0), facts: BridgeWords.line(of: $0)) }
                }
            }
        }
        .sidecarSheet(BridgeWords.withSessions(openKey, of: harnesses), id: \.id, onClose: { openKey = "" }) { harness in
            KitSheet(heading: BridgeWords.name(of: harness)) {
                KitRows(rows: harness.sessions) { session in
                    row(session, title: session.text.isEmpty ? BridgeWords.name(of: session) : sidecarName(session.text))
                }
            } foot: {}
        }
    }

    private func row(_ harness: BridgeScreen.Harness, title: String, facts: String? = nil) -> some View {
        KitRow(
            title: title,
            supporting: facts,
            end: end(harness),
            pill: ModelTierWords.pill(harness.tierId),
            action: harness.openId.isEmpty ? nil : { open(harness) }
        )
    }

    private func open(_ harness: BridgeScreen.Harness) {
        if harness.openId == SdkSidecarBridgeOpenSessions {
            openKey = harness.id
        } else {
            // the page that opens takes the sheet's place
            openKey = ""
            onOpen(harness)
        }
    }

    private func end(_ harness: BridgeScreen.Harness) -> KitEnd {
        guard let state = BridgeWords.harness(harness.statusId) else {
            return harness.openId.isEmpty ? .none : .go()
        }
        return harness.openId.isEmpty ? .status(state.dot, state.words) : .goStatus(state.dot, state.words)
    }
}
