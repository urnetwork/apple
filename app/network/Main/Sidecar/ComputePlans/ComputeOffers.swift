//
//  ComputeOffers.swift
//  URnetwork
//
//  Where the other pages offer compute: a machine of the network's own (T67),
//  the first suggestions (T68), and what members ask those who may buy for
//  (T66, Needs you). Each opens the plan sheets, and none stands outside the
//  signed-in app.
//

import SwiftUI
import URnetworkSdk

/// A machine of the network's own for its mail, or for its agents.
struct ComputeEnclaveOffer: View {
    @Environment(\.computePlans) private var plans

    let isIndexer: Bool

    var body: some View {
        if let plans {
            ComputeEnclaveOfferRow(plans: plans, isIndexer: isIndexer)
        }
    }
}

private struct ComputeEnclaveOfferRow: View {
    @ObservedObject var plans: ComputePlans

    let isIndexer: Bool

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(title: words, end: .go(), isWhole: true) { plans.openEnclave(isIndexer: isIndexer) }
            }
        }
    }

    // Compute Mini includes it: only a network known to be on it is told so
    private var words: String {
        if !isIndexer {
            return sidecarText("compute_service_enclaves")
        }
        return plans.screen?.currentPlanId == "mini"
            ? sidecarText("compute_tier_indexer") : sidecarText("cloud_kind_indexer_enclave")
    }
}

/// On the first screens of Burner and the Bot until it is done or put away.
/// `isUsed` is whether this tab was, and `onStart` starts it: nil where the
/// page itself asks for the first step, which then isn't suggested over it.
struct ComputeSuggestion: View {
    @Environment(\.computePlans) private var plans

    let isBurner: Bool
    let isUsed: Bool
    let onStart: (() -> Void)?

    var body: some View {
        if let plans {
            ComputeSuggestionFollowing(plans: plans, isBurner: isBurner, isUsed: isUsed, onStart: onStart)
        }
    }
}

private struct ComputeSuggestionFollowing: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @ObservedObject var plans: ComputePlans

    let isBurner: Bool
    let isUsed: Bool
    let onStart: (() -> Void)?

    private struct Used: Equatable {
        let isUsed: Bool
        let suggestionId: String
    }

    var body: some View {
        let suggestionId = plans.screen?.suggestionId ?? ""
        let own = isBurner ? SdkSidecarComputeSuggestionBurner : SdkSidecarComputeSuggestionBot
        Group {
            if suggestionId != own || (!isUsed && onStart != nil) {
                ComputeSuggestionCard(
                    suggestionId: suggestionId,
                    onOpen: { open(suggestionId, own: own) },
                    onDismiss: { plans.controller?.advanceSuggestion(suggestionId, isUsed: false) }
                )
            }
        }
        .task(id: Used(isUsed: isUsed, suggestionId: suggestionId)) {
            if isUsed, suggestionId == own {
                plans.controller?.advanceSuggestion(suggestionId, isUsed: true)
            }
        }
    }

    private func open(_ suggestionId: String, own: String) {
        if suggestionId == SdkSidecarComputeSuggestionCompute {
            plans.open(SdkSidecarComputeSheetPlans, actionId: "enclave")
        } else if suggestionId == own {
            onStart?()
        } else {
            deepLinkRouter.open(.place(isBurner ? .bot([]) : .burner([])))
        }
    }
}

/// One suggestion at a time, with a way to put it away.
struct ComputeSuggestionCard: View {
    let suggestionId: String
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        if let words {
            KitSection {
                KitGroup {
                    KitRow(
                        title: words,
                        end: .act(KitAction(label: sidecarText("dismiss"), run: onDismiss)),
                        isWhole: true,
                        action: onOpen
                    )
                }
            }
        }
    }

    private var words: String? {
        switch suggestionId {
        case SdkSidecarComputeSuggestionBurner: return sidecarText("compute_tier_burner")
        case SdkSidecarComputeSuggestionBot: return sidecarText("compute_tier_bot")
        case SdkSidecarComputeSuggestionCompute: return sidecarText("compute_tier_suggest")
        default: return nil
        }
    }
}

/// What members asked for, in Needs you. Opening one reads the plans again,
/// and never approves a charge.
struct ComputeRequests: View {
    @Environment(\.computePlans) private var plans

    var body: some View {
        if let plans {
            ComputeRequestList(plans: plans)
        }
    }
}

private struct ComputeRequestList: View {
    @ObservedObject var plans: ComputePlans

    var body: some View {
        let requests = plans.screen?.requests ?? []
        Group {
            if !requests.isEmpty {
                KitSection(title: sidecarText("compute_plans_title")) {
                    KitGroup {
                        ForEach(requests) { request in
                            KitRow(
                                title: title(request),
                                supporting: ComputePlanWords.purpose(request.actionId),
                                end: .go(),
                                isWhole: true
                            ) { plans.open(request) }
                        }
                    }
                }
            }
        }
        .onAppear { plans.controller?.refresh() }
    }

    private func title(_ request: ComputePlansScreen.Request) -> String {
        let plan = plans.screen?.plan(request.planId)?.name ?? sidecarText("compute_add_credit")
        return request.memberName.isEmpty
            ? sidecarText("compute_request_from_member", plan)
            : sidecarText("compute_request_from", sidecarName(request.memberName), plan)
    }
}
