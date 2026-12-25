//
//  ModelTiersView.swift
//  URnetwork
//
//  "Who can read your work" (DESIGN-UI T86): what each privacy tier means, who
//  is in it, and a switch for each. The page is in Settings > Models, and it
//  stands once over the first thing that uses a model or an enclave off the
//  person's devices: Continue there is the permission, for every tier that is
//  on.
//

import SwiftUI
import URnetworkSdk

struct ModelTiersView: View {
    var body: some View {
        SidecarDetailScreen(
            open: ModelTiersController.init,
            detailId: { $0.company?.id },
            onCloseDetail: { $0.closeCompany() }
        ) { screen, controller in
            ModelTiersPage(screen: screen ?? ModelTiersScreen(), controller: controller)
        } detail: { screen, controller in
            if let company = screen.company {
                KitScreen(title: ModelTierWords.company(name: company.name, kindId: company.kindId)) {
                    ModelTierCompany(company: company, controller: controller)
                }
            }
        }
    }
}

extension View {
    /// The page of the tiers over an act that waits for it. What waits goes on
    /// by itself once the page is accepted, here or on another device; the
    /// `onNotNow` gives the act up. `onAccepted` closes it where `isNeeded` is
    /// the view's own.
    func modelTiersSheet(
        isNeeded: Bool, onAccepted: @escaping () -> Void = {}, onNotNow: @escaping () -> Void
    ) -> some View {
        sidecarSheet(isNeeded ? ModelTiersNeed.act : nil, id: \.rawValue, onClose: onNotNow) { _ in
            ModelTiersSheet(onAccepted: onAccepted, onNotNow: onNotNow)
        }
    }
}

private enum ModelTiersNeed: String {
    case act
}

/// The page as a sheet, with Not now. A company opens in its place, and Back
/// leads to the page again.
struct ModelTiersSheet: View {
    /// closes it where what opened it doesn't by itself
    var onAccepted: () -> Void = {}
    let onNotNow: () -> Void

    var body: some View {
        SidecarScreen(open: ModelTiersController.init) { screen, controller in
            ModelTiersSheetContent(
                screen: screen ?? ModelTiersScreen(), controller: controller, onNotNow: onNotNow
            )
            .kitOnChange(of: screen?.isAccepted == true) { isAccepted in
                if isAccepted {
                    onAccepted()
                }
            }
        }
        // it is a page of its own, whatever it was opened from
        .environment(\.sidecarPages, nil)
        .environment(\.kitIsBesideList, false)
        .presentationDetents([.large])
    }
}

private struct ModelTiersSheetContent: View {
    let screen: ModelTiersScreen
    let controller: ModelTiersController?
    let onNotNow: () -> Void

    var body: some View {
        if let company = screen.company {
            KitSheet(heading: ModelTierWords.company(name: company.name, kindId: company.kindId)) {
                ModelTierCompany(company: company, controller: controller)
            } foot: {
                KitButton(
                    action: KitAction(label: String(localized: "Back")) { controller?.closeCompany() }, isFullWidth: true
                )
            }
        } else {
            KitSheet(heading: screen.heading, request: screen.asked) {
                ModelTiersContent(screen: screen, controller: controller)
            } foot: {
                VStack(spacing: KitSpace.s) {
                    if screen.canAccept || screen.isAccepting {
                        ModelTiersContinue(screen: screen, controller: controller)
                    }
                    KitButton(
                        action: KitAction(
                            label: String(localized: "Not now"), isEnabled: !screen.isAccepting, run: onNotNow
                        ),
                        weight: .text
                    )
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct ModelTiersPage: View {
    let screen: ModelTiersScreen
    let controller: ModelTiersController?

    var body: some View {
        let asks = screen.canAccept || screen.isAccepting
        KitScreen(title: screen.heading) {
            ModelTiersContent(screen: screen, controller: controller)
            KitRequestEnd()
        }
        .kitFoot(isShown: asks, request: asks ? screen.asked : nil) {
            ModelTiersContinue(screen: screen, controller: controller)
        }
    }
}

private extension ModelTiersScreen {
    /// The signed title, or the app's until that is read.
    var heading: String { title.isEmpty ? sidecarText("model_tiers_title") : title }
}

/// Continue, which waits until the end of the page was on the screen.
private struct ModelTiersContinue: View {
    let screen: ModelTiersScreen
    let controller: ModelTiersController?

    var body: some View {
        KitButton(
            action: KitAction(
                label: String(localized: "Continue"), isEnabled: screen.canAccept && controller != nil, needsAll: true
            ) { controller?.accept(textVersion: screen.textVersion) },
            weight: .primary,
            isFullWidth: true,
            isBusy: screen.isAccepting
        )
    }
}

/// The three tiers with a line between them, and under them what a model may
/// read.
private struct ModelTiersContent: View {
    let screen: ModelTiersScreen
    let controller: ModelTiersController?

    var body: some View {
        KitOutcome(screen.isChanged ? sidecarText("model_tiers_changed") : nil)
        if !screen.errorId.isEmpty {
            ModelFailure(actId: "", errorId: screen.errorId) { controller?.clearError() }
        }
        KitRead(
            shown: screen.shown,
            words: .page(empty: sidecarText("disclosures_failed"), failed: sidecarText("disclosures_failed")),
            skeletonCount: 3,
            onRetry: { controller?.refresh() }
        ) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                ForEach(Array(screen.tiers.enumerated()), id: \.element.id) { index, tier in
                    if 0 < index {
                        KitDivider()
                    }
                    ModelTierBlock(tier: tier, controller: controller)
                }
                if !screen.note.isEmpty {
                    KitPlainText(text: screen.note)
                        .padding(.top, KitSpace.m)
                }
            }
        }
        .padding(.top, KitSpace.gap(.block))
    }
}

/// A tier: its pill and its switch, what it means, and who is in it. One that
/// is off keeps its words.
private struct ModelTierBlock: View {
    let tier: ModelTiersScreen.Tier
    let controller: ModelTiersController?

    var body: some View {
        if let pill = ModelTierWords.pill(tier.tierId) {
            VStack(alignment: .leading, spacing: 0) {
                KitPillSwitch(
                    pill: pill, label: sidecarText("model_tiers_switch", pill.words), isOn: tier.isOn,
                    isEnabled: tier.canChange && !tier.isChanging && controller != nil
                ) { controller?.setTier(tier, isOn: $0) }
                KitPlainText(text: tier.text)
                KitNames(names: tier.companies.map { company in
                    KitName(
                        id: company.id,
                        text: ModelTierWords.company(name: company.name, kindId: company.kindId),
                        mark: company.isNew ? sidecarText("model_tiers_new") : nil,
                        action: company.canOpen ? { controller?.openCompany(company) } : nil
                    )
                })
                ForEach(tier.companies.compactMap(ModelTierWords.off), id: \.self) { KitPlainNote(text: $0) }
                if let lock = ModelTierWords.lock(tier) {
                    KitPlainNote(text: lock)
                }
            }
        }
    }
}

/// A company's whole disclosure, as Settings > Disclosures has it.
private struct ModelTierCompany: View {
    let company: ModelTiersScreen.CompanyPage
    let controller: ModelTiersController?

    var body: some View {
        if let pill = ModelTierWords.pill(company.tierId) {
            KitPillLine(pill: pill)
                .padding(.top, KitSpace.gap(.block))
        }
        KitRead(
            shown: company.shown,
            words: .page(empty: sidecarText("disclosures_failed"), failed: sidecarText("disclosures_failed")),
            onRetry: { controller?.refresh() }
        ) {
            if let text = company.text {
                DisclosureSections(text: text)
            }
        }
    }
}
