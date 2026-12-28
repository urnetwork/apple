//
//  NetworkSharesSheets.swift
//  URnetwork
//
//  The sheets of the shares with other networks, one at a time: picking what a
//  new one has, its code, a code from another network, and the question before
//  an act. A yes names what was on the screen (its revision), so that nothing
//  newer is agreed to.
//

import SwiftUI
import URnetworkSdk

struct NetworkSharesSheets: ViewModifier {
    let screen: NetworkSharesScreen
    let controller: NetworkSharesController?
    /// this page is the one that shows them
    let isShown: Bool
    /// the person enters a code
    @Binding var isEntering: Bool

    private enum Sheet {
        case draft(NetworkSharesScreen.Draft)
        case invite(NetworkSharesScreen.Invite)
        case code
        case review(NetworkSharesScreen.Review)

        var id: String {
            switch self {
            case .draft: return "draft"
            case .invite: return "invite"
            case .code: return "code"
            case .review: return "review"
            }
        }
    }

    private var sheet: Sheet? {
        guard isShown else { return nil }
        if let review = screen.review {
            return .review(review)
        }
        if let invite = screen.invite {
            return .invite(invite)
        }
        if let draft = screen.draft {
            return .draft(draft)
        }
        return isEntering || screen.look != nil ? .code : nil
    }

    func body(content: Content) -> some View {
        content
            .sidecarSheet(sheet, id: \.id, onClose: { sheet.map(close) }) { sheet in
                switch sheet {
                case .draft(let draft):
                    NetworkShareDraftSheet(draft: draft, refused: screen.codeNotice, controller: controller)
                case .invite(let invite):
                    NetworkShareInviteSheet(invite: invite) { controller?.closeInvite() }
                case .code:
                    NetworkShareCodeSheet(look: screen.look, refused: screen.codeNotice, controller: controller) {
                        close(.code)
                    }
                case .review(let review):
                    NetworkShareReviewSheet(review: review, controller: controller)
                }
            }
    }

    private func close(_ sheet: Sheet) {
        switch sheet {
        case .draft: controller?.cancelShare()
        case .invite: controller?.closeInvite()
        case .review: controller?.cancelReview()
        case .code:
            isEntering = false
            controller?.cancelLook()
        }
    }
}

// MARK: giving

private struct NetworkShareDraftSheet: View {
    let draft: NetworkSharesScreen.Draft
    let refused: NetworkSharesScreen.Notice?
    let controller: NetworkSharesController?

    @State private var query: String

    init(
        draft: NetworkSharesScreen.Draft, refused: NetworkSharesScreen.Notice?, controller: NetworkSharesController?
    ) {
        self.draft = draft
        self.refused = refused
        self.controller = controller
        _query = State(initialValue: draft.query)
    }

    var body: some View {
        KitSheet(heading: sidecarText("netshare_pick")) {
            if draft.isLarge {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("netshare_search"))
                }
            }
            KitSection {
                if draft.isReading, draft.candidates.isEmpty {
                    KitSkeleton(count: 3)
                } else if draft.candidates.isEmpty {
                    KitMessage(
                        text: sidecarText(draft.query.isEmpty ? "bridge_no_endpoints" : "bridge_no_matching"),
                        isInCard: true
                    )
                }
                KitRows(rows: draft.candidates) { target in
                    KitRow(
                        title: NetworkSharesWords.name(target),
                        supporting: NetworkSharesWords.facts(target),
                        end: .toggle(isOn: target.isOn) { controller?.set(target, isOn: $0) },
                        isEnabled: controller != nil && !draft.isMaking,
                        isWhole: true
                    )
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                NetworkShareRefused(notice: refused)
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !draft.isMaking) {
                        controller?.cancelShare()
                    },
                    primary: KitAction(
                        label: sidecarText("netshare_make_code"), isEnabled: draft.canMake && controller != nil
                    ) { controller?.makeInvite(draft) },
                    isBusy: draft.isMaking
                )
            }
        }
        .interactiveDismissDisabled(draft.isMaking)
        .sidecarSearch(query, in: controller) { controller?.search($0) }
    }
}

/// The code, this once.
private struct NetworkShareInviteSheet: View {
    let invite: NetworkSharesScreen.Invite
    let onClose: () -> Void

    @State private var isCopied = false

    var body: some View {
        KitSheet(heading: sidecarText("netshare_code")) {
            KitSection {
                KitCode(text: invite.code)
                    .privacySensitive()
            }
            KitSection {
                KitPlainText(text: sidecarText("netshare_code_line"))
                if let endsAt = invite.endsAt {
                    KitNote(text: sidecarText("bot_thr_until", NetworkSharesWords.date(endsAt)))
                }
            }
            NetworkShareTargets(title: sidecarText("netshare_targets"), targets: invite.targets)
        } foot: {
            VStack(spacing: KitSpace.s) {
                SecretSendButton(
                    label: String(localized: "Share"), title: sidecarText("netshare_title"), secret: invite.code
                )
                KitButton(
                    action: KitAction(label: String(localized: "Copy")) {
                        if KitCopy.copy(invite.code, isSecret: true) {
                            isCopied = true
                            KitAnnouncement.say(String(localized: "Copied"))
                        }
                    },
                    isFullWidth: true
                )
                KitButton(action: KitAction(label: String(localized: "Done"), run: onClose), isFullWidth: true)
            }
        }
        .secretForm()
        // a swipe, a click outside or Escape would lose it until it was copied
        .sheetHeld(!isCopied)
    }
}

// MARK: taking

private struct NetworkShareCodeSheet: View {
    let look: NetworkSharesScreen.Look?
    let refused: NetworkSharesScreen.Notice?
    let controller: NetworkSharesController?
    let onClose: () -> Void

    @StateObject private var entry = SecretEntry()
    /// it was accepted, so the sheet goes with what it showed
    @State private var isAccepted = false
    /// a code was looked at here: what came of an act before isn't of this sheet
    @State private var hasLooked = false

    private var isReading: Bool { look?.stateId == SdkSidecarNetworkShareLookReading }
    /// what a yes here agrees to
    private var offer: NetworkSharesScreen.Look? {
        look.flatMap { $0.stateId == SdkSidecarNetworkShareLookReady ? $0 : nil }
    }

    var body: some View {
        KitSheet(
            heading: sidecarText("netshare_enter_code"),
            request: offer.map { AnyHashable($0.revision) }
        ) {
            if let look, let problem = NetworkSharesWords.look(look.stateId) {
                KitSection {
                    KitMessage(text: problem, isInCard: true)
                        .onAppear { KitAnnouncement.say(problem) }
                }
            }
            if let offer {
                KitSection {
                    KitPlainText(text: sidecarText(
                        "netshare_look_from", NetworkSharesWords.network(offer.networkName, id: offer.networkId)
                    ))
                }
                NetworkShareTargets(targets: offer.targets)
                KitSection {
                    KitPlainText(text: sidecarText(
                        "netshare_accept_line", NetworkSharesWords.network(offer.networkName)
                    ))
                    NameReportLink(name: offer.networkName, placeId: SdkSidecarNameReportPlaceShare)
                }
            } else {
                KitSection {
                    SecretField(
                        label: sidecarText("netshare_code_field"), entry: entry,
                        note: isReading ? sidecarText("netshare_look_reading") : nil, isEnabled: !isReading,
                        hasEye: true
                    )
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                NetworkShareRefused(notice: hasLooked ? refused : nil)
                KitButtonPair(
                    secondary: KitAction(
                        label: String(localized: "Cancel"), isEnabled: offer?.isAccepting != true, run: onClose
                    ),
                    primary: primary,
                    isBusy: isReading || offer?.isAccepting == true
                )
            }
        }
        .secretForm()
        .interactiveDismissDisabled(offer?.isAccepting == true)
        .onDisappear { entry.clear() }
        .kitOnChange(of: look?.stateId) { stateId in
            if stateId != nil {
                hasLooked = true
            }
        }
        .kitOnChange(of: look?.isAccepting) { isAccepting in
            if isAccepting == true {
                isAccepted = true
            } else if isAccepting == nil, isAccepted {
                onClose()
            }
        }
    }

    private var primary: KitAction {
        guard let offer else {
            return KitAction(
                label: String(localized: "Continue"), isEnabled: !entry.isEmpty && !isReading && controller != nil
            ) { controller?.look(entry.text) }
        }
        return KitAction(label: sidecarText("netshare_accept"), isEnabled: controller != nil, needsAll: true) {
            entry.clear()
            controller?.accept(offer)
        }
    }
}

/// Why the press right under it came to nothing. The list below the sheet has it
/// too, and says it aloud.
private struct NetworkShareRefused: View {
    let notice: NetworkSharesScreen.Notice?

    var body: some View {
        if let notice {
            KitNote(text: NetworkSharesWords.notice(notice), tone: .caution)
        }
    }
}

// MARK: the question before an act

private struct NetworkShareReviewSheet: View {
    let review: NetworkSharesScreen.Review
    let controller: NetworkSharesController?

    private var isTurningOn: Bool { review.actId == SdkSidecarNetworkShareActTurnOn }
    private var act: String { NetworkSharesWords.act(review.actId) ?? sidecarText("netshare_title") }
    /// what the other network, or this device, can reach after it
    private var opens: Bool { isTurningOn || review.actId == SdkSidecarNetworkShareActUse }

    var body: some View {
        KitSheet(heading: act, request: AnyHashable(review.revision)) {
            KitSection {
                if !isTurningOn {
                    KitPlainText(text: NetworkSharesWords.network(
                        review.share.networkName, id: review.share.networkId
                    ))
                }
                if let question = NetworkSharesWords.question(review) {
                    KitPlainText(text: question)
                }
            }
            if opens {
                NetworkShareTargets(targets: review.share.targets)
            }
            KitPageNote(NetworkSharesWords.serversLearn(review.serversLearnId))
            if isTurningOn {
                if !review.share.checkNumber.isEmpty {
                    KitSection(note: sidecarText("netshare_check_line")) {
                        KitGroup { NetworkShareCheck(number: review.share.checkNumber) }
                    }
                }
                if !review.lifetimeIds.isEmpty {
                    KitSection(title: sidecarText("filelink_ends")) {
                        KitChoice(
                            label: sidecarText("filelink_ends"),
                            options: review.lifetimeIds.map {
                                KitOption(id: $0, label: NetworkSharesWords.lifetime($0))
                            },
                            selected: review.lifetimeId
                        ) { controller?.setLifetime($0) }
                    }
                }
            }
            if review.isReading {
                KitSkeleton(count: 2)
                    .padding(.top, KitSpace.gap(.block))
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancelReview() },
                primary: KitAction(
                    label: act,
                    isDanger: NetworkSharesWords.isDanger(review.actId),
                    isEnabled: controller != nil && !review.isReading,
                    needsAll: true
                ) { controller?.confirm(review) }
            )
        }
    }
}
