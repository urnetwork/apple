//
//  NetworkSharesView.swift
//  URnetwork
//
//  Bridge > Shared with other networks: what this network lets others use, and
//  what others let this one use. Every act is a question first, and none is an
//  agent's to do.
//

import SwiftUI
import URnetworkSdk

struct NetworkSharesView: View {
    /// a row of Bridge's that a new share begins with, "" for none
    let targetKey: String
    let openApprovals: () -> Void

    @State private var isEntering = false

    var body: some View {
        SidecarDetailScreen(
            open: { NetworkSharesController($0, targetKey: targetKey) },
            detailId: { $0.selected?.id },
            onCloseDetail: { $0.select(nil) }
        ) { screen, controller in
            let screen = screen ?? NetworkSharesScreen()
            NetworkSharesPage(
                screen: screen, controller: controller, openApprovals: openApprovals, onEnter: { isEntering = true }
            )
            .modifier(NetworkSharesSheets(
                screen: screen, controller: controller, isShown: screen.selected == nil, isEntering: $isEntering
            ))
        } detail: { screen, controller in
            if let share = screen.selected {
                NetworkSharePage(share: share, screen: screen, controller: controller, openApprovals: openApprovals)
                    .modifier(NetworkSharesSheets(
                        screen: screen, controller: controller, isShown: true, isEntering: $isEntering
                    ))
            }
        }
    }
}

private struct NetworkSharesPage: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: NetworkSharesScreen
    let controller: NetworkSharesController?
    let openApprovals: () -> Void
    let onEnter: () -> Void

    var body: some View {
        KitScreen(title: sidecarText("netshare_title")) {
            if screen.selected == nil {
                NetworkSharesOutcome(screen: screen, controller: controller, openApprovals: openApprovals)
            }
            if screen.isSelectedGone {
                KitSection {
                    KitMessage(
                        text: sidecarText("netshare_selected_gone"),
                        action: KitAction(label: String(localized: "Got it")) { controller?.select(nil) },
                        isInCard: true
                    )
                }
            }
            KitPageNote(NetworkSharesWords.blocked(screen.blockedId))
            KitSection {
                KitRead(
                    shown: screen.shown,
                    words: .page(
                        empty: sidecarText("netshare_empty"), failed: sidecarText("bridge_list_unavailable")
                    ),
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {}
            }
            if screen.shown.body == .content {
                shares(screen.given, title: sidecarText("netshare_given"))
                shares(screen.taken, title: sidecarText("netshare_taken"))
                KitPageNote(screen.isCut ? sidecarText("netshare_cut") : nil)
            }
        }
        .kitFoot(isShown: screen.mayShare) {
            KitButtonPair(
                secondary: KitAction(
                    label: sidecarText("netshare_enter_code"), isEnabled: controller != nil, run: onEnter
                ),
                primary: KitAction(label: sidecarText("netshare_share"), isEnabled: controller != nil) {
                    controller?.startShare()
                }
            )
        }
    }

    @ViewBuilder
    private func shares(_ shares: [NetworkSharesScreen.Share], title: String) -> some View {
        if !shares.isEmpty {
            KitSection(title: title) {
                KitRows(rows: shares) { share in
                    KitRow(
                        title: NetworkSharesWords.title(share),
                        supporting: NetworkSharesWords.row(share),
                        end: share.isActing ? .busy : .go(),
                        isSelected: besideId == share.id,
                        isWhole: true,
                        action: { controller?.select(share) }
                    )
                }
            }
        }
    }
}

/// How the last act went, and one that waits for somebody's yes.
private struct NetworkSharesOutcome: View {
    let screen: NetworkSharesScreen
    let controller: NetworkSharesController?
    let openApprovals: () -> Void

    var body: some View {
        if screen.isWaiting {
            KitSection {
                KitAttention(
                    title: sidecarText("netshare_waiting_approval"),
                    actions: [KitAction(label: sidecarText("other_device_review"), run: openApprovals)]
                )
            }
        }
        if let notice = screen.notice {
            let words = NetworkSharesWords.notice(notice)
            KitSection {
                KitMessage(
                    text: words, action: KitAction(label: String(localized: "Got it")) { controller?.dismissNotice() },
                    isInCard: true
                )
                .onAppear { KitAnnouncement.say(words) }
            }
        }
    }
}

/// One share, whole.
private struct NetworkSharePage: View {
    let share: NetworkSharesScreen.Share
    let screen: NetworkSharesScreen
    let controller: NetworkSharesController?
    let openApprovals: () -> Void

    var body: some View {
        KitScreen(title: NetworkSharesWords.title(share)) {
            NetworkSharesOutcome(screen: screen, controller: controller, openApprovals: openApprovals)
            if let due = NetworkSharesWords.due(share) {
                KitSection {
                    KitAttention(title: due, actions: [])
                }
            }
            KitSection {
                if let id = NetworkSharesWords.id(share) {
                    KitNote(text: id)
                }
                if let state = NetworkSharesWords.state(share) {
                    KitPlainText(text: state)
                }
                if let reason = NetworkSharesWords.reason(share) {
                    KitNote(text: reason)
                }
            }
            if !share.checkNumber.isEmpty {
                KitSection {
                    KitGroup { NetworkShareCheck(number: share.checkNumber) }
                }
            }
            NetworkShareTargets(title: sidecarText("netshare_targets"), targets: share.targets)
            // an act that a newer sdk names has no words here
            ForEach(share.actIds.filter { NetworkSharesWords.act($0) != nil }, id: \.self) { id in
                KitButton(
                    action: KitAction(
                        label: NetworkSharesWords.act(id) ?? "", isDanger: NetworkSharesWords.isDanger(id),
                        isEnabled: controller != nil && !share.isActing
                    ) { controller?.ask(id, of: share) },
                    weight: id == share.actIds.first && !NetworkSharesWords.isDanger(id) ? .primary : .secondary,
                    isFullWidth: true,
                    isBusy: share.isActing && id == share.actIds.first
                )
                .padding(.top, KitSpace.gap(id == share.actIds.first ? .block : .tight))
            }
        }
    }
}

/// The digits that both people see, whole and left to right.
struct NetworkShareCheck: View {
    let number: String

    var body: some View {
        KitFacts(facts: [KitFact(label: sidecarText("netshare_check_number"), value: sidecarAddress(number))])
            .privacySensitive()
    }
}

/// Everything in a share: nothing of it is left out where somebody decides.
struct NetworkShareTargets: View {
    var title: String?
    let targets: [NetworkSharesScreen.Target]

    var body: some View {
        if !targets.isEmpty {
            KitSection(title: title) {
                KitRows(rows: targets) { target in
                    KitRow(
                        title: NetworkSharesWords.name(target),
                        supporting: KitRules.facts([
                            NetworkSharesWords.facts(target),
                            target.hereAddress.isEmpty
                                ? nil
                                : "\(sidecarText("netshare_here")): \(sidecarAddress(target.hereAddress))",
                        ]),
                        end: target.hereAddress.isEmpty || target.isGone
                            ? .none
                            : .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(target.hereAddress) }),
                        isWhole: true
                    )
                }
            }
        }
    }
}
