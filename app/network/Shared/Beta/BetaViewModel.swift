//
//  BetaViewModel.swift
//  URnetwork
//
//  Account › Beta's actions: Request beta, Leave the waitlist or the beta,
//  a member's link, and the card's impression, each with its event
//  (BetaEvents). The state itself is the plan read's (EarlyAccessState):
//  after a request or a leave the plan is read again, and the screen shows
//  what the server answers. Admission sends no email or push (Q9), so the
//  app sees it at its next plan read.
//
//  Leaving only asks the server: Burner and Bot turn off for the account,
//  and nothing on the device is deleted (Q19).
//

import Foundation

/// The answer to a request or a leave.
enum EarlyAccessCallResult: Equatable {
    case done
    /// The server refuses guest networks (Q18): the card shows the guest line.
    case guest
    /// Anything else: nothing changed, and the card says it did not go through.
    case failed
}

/// The beta's two calls, POST /early-access/request and /early-access/leave
/// with `{program}`, through the sdk.
@MainActor
protocol EarlyAccessCalling {
    func request(program: String) async -> EarlyAccessCallResult
    func leave(program: String) async -> EarlyAccessCallResult
}

@MainActor
final class BetaViewModel: ObservableObject {

    /// A call is on its way; the buttons wait.
    @Published private(set) var inFlight: Bool = false
    /// The server answered that this network is a guest.
    @Published private(set) var refusedAsGuest: Bool = false
    /// The last call did not go through.
    @Published private(set) var failed: Bool = false
    /// Leave's confirmation shows.
    @Published var confirmingLeave: Bool = false

    private let isCurrent: () -> Bool
    private let currentCard: () -> BetaCard
    private let calls: EarlyAccessCalling
    private let readPlan: () async -> Void
    private let send: (BetaEvents.Event) -> Void
    /// The card's impression was sent for this appearance.
    private var cardShownSent = false

    init(
        calls: EarlyAccessCalling,
        readPlan: @escaping () async -> Void,
        isCurrent: @escaping () -> Bool = { true },
        currentCard: @escaping () -> BetaCard = { .hidden },
        send: @escaping (BetaEvents.Event) -> Void
    ) {
        self.calls = calls
        self.isCurrent = isCurrent
        self.currentCard = currentCard
        self.readPlan = readPlan
        self.send = send
    }

    /// The card the screen draws: the guest line once the server refused the
    /// account as a guest, whatever the plan read last said.
    func shownCard(_ card: BetaCard) -> BetaCard {
        guard isCurrent() else { return .hidden }
        if refusedAsGuest && card != .hidden {
            return .guest
        }
        return card
    }

    /// The conversion sheet has already started a balance read. A fresh plan
    /// decides what the converted account sees, including another refusal.
    func signInMethodAdded() async {
        guard isCurrent(), refusedAsGuest else { return }
        await readPlan()
        guard isCurrent() else { return }
        refusedAsGuest = false
    }

    /// The screen shows `card`: one impression per appearance, and none for
    /// nothing shown.
    func cardShown(_ card: BetaCard) {
        guard isCurrent(), card.shows, !cardShownSent else { return }
        cardShownSent = true
        send(BetaEvents.cardShown())
    }

    /// The screen went away: its next appearance is a new impression.
    func cardHidden() {
        cardShownSent = false
    }

    /// Request beta: one tap; the account is the request (nothing is typed).
    func request() async {
        guard isCurrent(), !inFlight else { return }
        inFlight = true
        failed = false
        let result = await calls.request(program: EarlyAccessProgram.sidecar)
        guard isCurrent() else {
            inFlight = false
            return
        }
        switch result {
        case .done:
            send(BetaEvents.requested())
            await readPlan()
        case .guest:
            refusedAsGuest = true
        case .failed:
            failed = true
        }
        inFlight = false
    }

    /// Leave, after its confirmation: from the waitlist or from the beta,
    /// as the card was when the person confirmed.
    func leave(from card: BetaCard) async {
        guard isCurrent(), !inFlight else { return }
        let from: BetaEvents.LeftFrom
        switch card {
        case .waiting:
            from = .waitlist
        case .member:
            from = .beta
        case .hidden, .guest, .request:
            confirmingLeave = false
            return
        }
        inFlight = true
        failed = false
        confirmingLeave = false
        let result = await calls.leave(program: EarlyAccessProgram.sidecar)
        guard isCurrent() else {
            inFlight = false
            return
        }
        switch result {
        case .done:
            send(BetaEvents.left(from: from))
            await readPlan()
        case .guest:
            refusedAsGuest = true
        case .failed:
            failed = true
        }
        inFlight = false
    }

    /// A button may still be visible while a sign-in or plan is changing.
    /// Keep the navigation itself behind the same check as the event.
    func openLink(_ link: BetaLink, open: (URL) -> Void) {
        guard isCurrent(), !inFlight,
              case let .member(member) = shownCard(currentCard()),
              member.links.contains(link) else { return }
        if let event = BetaEvents.linkTapped(link.platform) {
            send(event)
        }
        open(link.url)
    }
}
