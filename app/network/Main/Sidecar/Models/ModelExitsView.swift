//
//  ModelExitsView.swift
//  URnetwork
//
//  T24, Leaves from: for every provider or one of them, how its calls leave
//  now and the ways there are, each with what the company would see. One that
//  can't be chosen stays, with why.
//

import SwiftUI
import URnetworkSdk

struct ModelExitsView: View {
    /// "" for every provider
    var provider = ""
    /// the way that a run just found it could not take
    var away = ""

    var body: some View {
        SidecarScreen(open: { [provider, away] in ModelExitsController($0, provider: provider, away: away) }) {
            ModelExitsPage(screen: $0, controller: $1)
        }
    }
}

private struct ModelExitsPage: View {
    let screen: ModelExitsScreen?
    let controller: ModelExitsController?

    var body: some View {
        KitScreen(title: sidecarText("models_exits_title")) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    if screen?.hasFailed == true {
                        KitMessage(
                            text: sidecarText("models_change_failed"),
                            action: KitAction(label: String(localized: "Got it")) { controller?.clearFailure() },
                            isInCard: true
                        )
                    }
                    if let exits = screen?.exits, 1 < exits.count {
                        KitFilters(
                            options: exits.map {
                                KitOption(
                                    id: $0.provider,
                                    label: $0.providerName.isEmpty ? sidecarText("models_exits_all") : $0.providerName
                                )
                            },
                            selected: [screen?.now?.provider ?? ""],
                            onToggle: { controller?.open(provider: $0) }
                        )
                    }
                    if screen?.now?.isTee == true {
                        KitNote(text: sidecarText("models_exits_tee"))
                    }
                    KitRead(
                        shown: screen?.shown ?? .loading,
                        words: .page(
                            empty: sidecarText("models_exits_refused_policy"),
                            failed: sidecarText("models_unread"),
                            notAllowed: sidecarText("sidecar_state_unavailable")
                        ),
                        onRetry: { controller?.retry() }
                    ) {
                        KitGroup {
                            ForEach(screen?.ways ?? []) { way in
                                ModelExitsWayRow(way: way, isOwn: screen?.now?.isOwn != false) {
                                    controller?.choose(way)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// What the company sees is what the person chooses by, so no part is cut.
struct ModelExitsWayRow: View {
    let way: ModelExitsScreen.Way
    /// the person chose it for this provider alone
    let isOwn: Bool
    /// nil where there is nothing to choose with yet
    let onChoose: (() -> Void)?

    var body: some View {
        KitRow(
            title: ModelExitsWords.way(way.kindId, target: way.target),
            supporting: KitRules.facts([
                ModelExitsWords.sees(way.kindId),
                way.isChosen && !isOwn ? sidecarText("models_exits_not_chosen") : nil,
                ModelExitsWords.refusal(way),
            ]),
            end: .choice(isChosen: way.isChosen),
            isEnabled: way.canChoose || way.isChosen,
            isWhole: true,
            action: way.canChoose ? onChoose : nil
        )
    }
}

enum ModelExitsWords {
    /// "This device", "URnetwork in Germany", "office, an exit of your
    /// network".
    static func way(_ kindId: String, target: String) -> String {
        switch kindId {
        case SdkSidecarModelExitDevice: return sidecarText("models_exits_device")
        case SdkSidecarModelExitAuto:
            return target.isEmpty ? sidecarText("models_exits_auto") : sidecarText("models_exits_auto_country", place(target))
        case SdkSidecarModelExitNamed: return sidecarText("models_exits_exit", sidecarName(target))
        case SdkSidecarModelExitEnclave: return sidecarText("models_exits_enclave", sidecarName(target))
        default: return sidecarText("models_exits_unknown")
        }
    }

    /// What the company would see. Nil for a way this app doesn't know.
    static func sees(_ kindId: String) -> String? {
        switch kindId {
        case SdkSidecarModelExitDevice: return sidecarText("models_exits_sees_device")
        case SdkSidecarModelExitAuto, SdkSidecarModelExitNamed: return sidecarText("models_exits_sees_exit")
        case SdkSidecarModelExitEnclave: return sidecarText("models_exits_sees_enclave")
        default: return nil
        }
    }

    /// Why a way can't be chosen, in the core's words where the app has none.
    static func refusal(_ way: ModelExitsScreen.Way) -> String? {
        if way.isAway {
            return sidecarText("models_exits_away", self.way(way.kindId, target: way.target))
        }
        if way.canChoose || way.isChosen {
            return nil
        }
        switch way.refusedId {
        case "page": return sidecarText("models_exits_refused_page")
        case "policy": return sidecarText("models_exits_refused_policy")
        case "egress_mode": return sidecarText("models_exits_refused_egress_mode")
        default: return way.refusal.isEmpty ? sidecarText("models_exits_refused_policy") : way.refusal
        }
    }

    private static func place(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code.uppercased()
    }
}
