//
//  ComputeEnclaveView.swift
//  URnetwork
//
//  An enclave of the network's own (DESIGN-UI T67), for its mail and search or
//  for a person's agents (T3): the machine, its seller and the month set
//  aside, then the exact terms the device answered, before it starts. No
//  seller is ever chosen for the person.
//

import SwiftUI
import URnetworkSdk

struct ComputeEnclaveView: View {
    let screen: ComputePlansScreen
    let launch: ComputePlansScreen.Launch
    let controller: ComputePlansController?
    let onCloud: () -> Void

    var body: some View {
        if launch.stateId == SdkSidecarComputeLaunchStarted {
            EmptyView()
        } else if let terms = launch.terms {
            ComputeEnclaveReview(terms: terms)
        } else if launch.shown.body == .skeleton {
            KitSection { KitSkeleton(count: 3) }
        } else if launch.shown.body != .content, screen.sellers.isEmpty {
            KitSection {
                KitMessage(
                    text: sidecarText("compute_launch_unread"),
                    action: launch.shown.canRetry
                        ? KitAction(label: String(localized: "Retry")) { controller?.refresh() } : nil,
                    isInCard: true
                )
            }
            ComputeOwnCloudRow(onOpen: onCloud)
        } else {
            ComputeEnclaveChoice(screen: screen, launch: launch, controller: controller, onCloud: onCloud)
        }
    }
}

// MARK: the choice

private struct ComputeEnclaveChoice: View {
    @State private var search = ""

    let screen: ComputePlansScreen
    let launch: ComputePlansScreen.Launch
    let controller: ComputePlansController?
    let onCloud: () -> Void

    var body: some View {
        // what runs is not what is being started, so each has its heading
        enclaves(sidecarText("compute_launch_already_running"), screen.enclaves.filter(\.isRunning))
        enclaves(sidecarText("compute_launch_start_again"), screen.enclaves.filter { !$0.isRunning })
        if launch.restartId.isEmpty {
            KitSection {
                BotAnswerField(label: sidecarText("compute_launch_name"), held: launch.name) {
                    controller?.setName($0)
                }
            }
            if 1 < screen.shapes.count {
                KitSection(title: sidecarText("compute_launch_machine")) {
                    KitChoice(
                        label: sidecarText("compute_launch_machine"),
                        options: screen.shapes.map { KitOption(id: $0, label: $0) },
                        selected: launch.shape,
                        onSelect: { controller?.setShape($0) }
                    )
                }
            }
            if 0 < launch.shapeMoreNanoUsd {
                KitSection {
                    KitNote(text: sidecarText("compute_tier_more", ComputePlanWords.money(launch.shapeMoreNanoUsd)))
                }
            }
        }
        KitSection(title: KitRules.facts([sidecarText("compute_launch_sellers"), launch.shape])) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                sellers
            }
        }
        if !screen.sellers.contains(where: { !$0.cloud.isEmpty }) {
            ComputeOwnCloudRow(onOpen: onCloud)
        }
        if 0 < launch.reserveNanoUsd || !launch.provider.isEmpty {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("compute_launch_reserve"),
                        supporting: launch.reserveNanoUsd == 0 ? nil : sidecarText(
                            "compute_tier_reserve", ComputePlanWords.money(launch.reserveNanoUsd)
                        ),
                        end: .toggle(isOn: launch.isReserved) { controller?.setReserved($0) },
                        isWhole: true
                    )
                }
                KitNote(text: sidecarText("compute_tier_return"))
                    .padding(.top, KitSpace.s)
            }
        }
    }

    @ViewBuilder
    private func enclaves(_ title: String, _ enclaves: [ComputePlansScreen.Enclave]) -> some View {
        if !enclaves.isEmpty {
            KitSection(title: title) {
                KitGroup {
                    ForEach(enclaves) { enclave in
                        KitRow(
                            title: enclave.name,
                            supporting: ModelWords.lines(
                                [
                                    enclave.reservedUntil.map {
                                        sidecarText(
                                            "compute_tier_reserved", $0.formatted(date: .abbreviated, time: .omitted),
                                            ComputePlanWords.money(enclave.reserveLeftNanoUsd)
                                        )
                                    },
                                ].compactMap { $0 },
                                enclave.isTierOff ? sidecarText("model_tiers_enclave_off") : nil
                            ),
                            end: enclave.isRunning ? .none : .choice(isChosen: enclave.isChosen),
                            isWhole: true,
                            pill: ModelTierWords.pill(enclave.tierId),
                            action: enclave.isRunning ? nil : {
                                controller?.choose(enclaveId: enclave.isChosen ? "" : enclave.id)
                            }
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sellers: some View {
        if launch.isLarge || !launch.search.isEmpty || !search.isEmpty {
            KitSearch(text: $search, label: sidecarText("compute_sellers_search"))
                .onChange(of: search) { controller?.search($0) }
        }
        if screen.sellers.isEmpty {
            KitMessage(
                text: ComputePlanWords.reason(launch.sellersReasonId) ?? sidecarText("compute_launch_no_sellers"),
                isInCard: true
            )
        } else {
            LazyVStack(spacing: 0) {
                KitRows(rows: screen.sellers) { seller in
                    KitRow(
                        title: seller.cloud.isEmpty
                            ? seller.providerName : KitRules.facts([seller.label, seller.cloudHolder]) ?? "",
                        supporting: ComputePlanWords.seller(seller),
                        end: seller.cloud.isEmpty ? .choice(isChosen: seller.isChosen) : .go(),
                        isEnabled: !seller.isTierOff,
                        isWhole: true,
                        pill: ModelTierWords.pill(seller.tierId)
                    ) {
                        if seller.cloud.isEmpty {
                            controller?.choose(seller)
                        } else {
                            onCloud()
                        }
                    }
                }
            }
        }
        if screen.sellers.count < launch.sellerCount {
            KitButton(
                action: KitAction(label: sidecarText("compute_sellers_more")) { controller?.showMoreSellers() },
                weight: .text
            )
        }
    }
}

/// A cloud account of the person's own, which has its own setup.
private struct ComputeOwnCloudRow: View {
    let onOpen: () -> Void

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("cloud_setup_entry"), end: .go(), action: onOpen)
            }
        }
    }
}

// MARK: the terms

/// The terms the device answered. The button starts these and nothing else.
struct ComputeEnclaveReview: View {
    let terms: ComputePlansScreen.Terms

    var body: some View {
        KitSection {
            KitGroup {
                KitFacts(facts: ComputePlanWords.facts(terms))
            }
            if !terms.regionClaim.isEmpty {
                KitNote(text: sidecarText("compute_holder_claim", terms.regionClaim))
                    .padding(.top, KitSpace.s)
            }
        }
        // who could read what runs there is what the person decides by
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                ForEach(ComputePlanWords.holds(terms), id: \.self) { KitPlainText(text: $0) }
            }
        }
    }
}
