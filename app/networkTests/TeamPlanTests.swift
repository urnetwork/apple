//
//  TeamPlanTests.swift
//  networkTests
//
//  What the page of the Team plan says of a price, a payment and a change of
//  the seats, and how far the seats can be set (DESIGN-UI A4, TM1).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct TeamPlanTests {
    /// A payment that failed is said on the Team's page, before Billing is
    /// opened, and a plan that is in order says nothing there.
    @Test func theTeamsPageSaysThatAPaymentFailed() {
        var screen = TeamPlanScreen()
        screen.isPaymentDue = true
        #expect(TeamPlanWords.standing(screen) == nil)
        screen.shown = KitShown(body: .content)
        screen.isPlanOn = true
        #expect(TeamPlanWords.standing(screen) == sidecarText("team_plan_payment_due"))
        screen.isPaymentDue = false
        #expect(TeamPlanWords.standing(screen) == nil)
        screen.isPlanOn = false
        #expect(TeamPlanWords.standing(screen) == sidecarText("team_plan_none"))
    }

    private func term(storePrice: String = "", firstSeats: Int64 = 3) -> TeamPlanScreen.Term {
        .init(
            id: SdkSidecarTeamTermMonth, isChosen: true, firstSeats: firstSeats, storePrice: storePrice,
            firstSeatsNanoUsd: firstSeats == 0 ? 0 : 20_000_000_000, seatNanoUsd: 7_000_000_000
        )
    }

    // MARK: what is for sale

    @Test func aStoresPriceStandsAlone() {
        let words = TeamPlanWords.price(term(storePrice: "19,99 €"))
        #expect(words.contains("19,99 €"))
        #expect(!words.contains(ComputePlanWords.money(20_000_000_000)))
        #expect(!words.contains(ComputePlanWords.money(7_000_000_000)))
    }

    /// A Team whose first seats a store bills buys only the others here.
    @Test func furtherSeatsAreSoldWithoutThePriceOfTheFirst() {
        let whole = TeamPlanWords.price(term())
        #expect(whole.contains(ComputePlanWords.money(20_000_000_000)))
        #expect(whole.contains(ComputePlanWords.money(7_000_000_000)))
        let further = TeamPlanWords.price(term(firstSeats: 0))
        #expect(!further.contains(sidecarText("team_plan_first_seats", Int64(0))))
        #expect(!further.contains(ComputePlanWords.money(0)))
        #expect(further.contains(ComputePlanWords.money(7_000_000_000)))
    }

    @Test func theButtonHasThePriceThatItCharges() {
        var button = ComputePlansScreen.Button()
        button.actId = SdkSidecarComputeActPlan
        #expect(TeamPlanWords.button(button) == sidecarText("team_plan_buy"))
        button.nanoUsd = 34_000_000_000
        #expect(TeamPlanWords.button(button).contains(ComputePlanWords.money(34_000_000_000)))
        // and how often it is paid
        #expect(TeamPlanWords.button(button, termId: SdkSidecarTeamTermYear).contains(sidecarText("yearly")))
        // the store's own words come before any other price
        button.storePrice = "19,99 €"
        #expect(TeamPlanWords.button(button).contains("19,99 €"))
        #expect(!TeamPlanWords.button(button).contains(ComputePlanWords.money(34_000_000_000)))
    }

    /// Each note has a sentence, and an amount only where one is known.
    @Test func everyNoteIsSaid() {
        let noteIds = [
            SdkSidecarTeamNoteBecomesTeam, SdkSidecarTeamNoteTransferStops, SdkSidecarTeamNoteTransferBilled,
            SdkSidecarTeamNoteProEnds, SdkSidecarTeamNoteProGoesOn, SdkSidecarTeamNoteProBeside,
        ]
        for noteId in noteIds {
            #expect(TeamPlanWords.note(.init(noteId: noteId, nanoUsd: 3_000_000_000, marketId: "")) != nil, "\(noteId)")
        }
        for noteId in [SdkSidecarTeamNoteTransferStops, SdkSidecarTeamNoteProEnds] {
            let words = TeamPlanWords.note(.init(noteId: noteId, nanoUsd: 0, marketId: "")) ?? ""
            #expect(!words.contains(ComputePlanWords.money(0)), "\(noteId)")
        }
        // nobody pays beside one that the page can't say
        let newer = TeamPlanScreen.Note(noteId: "of a newer sdk", nanoUsd: 0, marketId: "")
        #expect(TeamPlanWords.note(newer) == nil)
        var screen = TeamPlanScreen()
        #expect(TeamPlanWords.isTold(screen))
        screen.notes = [newer]
        #expect(!TeamPlanWords.isTold(screen))
    }

    /// Storage on the person's own devices is a reason of its own, in the
    /// button's place, and never "Coming soon". Where it can move, the button
    /// goes there and takes no money.
    @Test func storageOnOnesOwnDevicesIsSaidAndMovesFirst() {
        let words = sidecarText("plan_own_storage")
        #expect(TeamPlanWords.reason(SdkSidecarComputeReasonOwnStorage) == words)
        #expect(ComputePlanWords.reason(SdkSidecarComputeReasonOwnStorage) == words)
        #expect(ComputePlanWords.error(SdkSidecarComputeErrorOwnStorage) == words)
        #expect(TeamPlanWords.reasons(.init(addReasonId: SdkSidecarComputeReasonOwnStorage)) == [words])
        var screen = TeamPlanScreen()
        screen.button.actId = SdkSidecarTeamActMove
        #expect(!screen.isOffer)
        #expect(TeamPlanWords.button(screen.button) == String(localized: "Continue"))
        screen.purchase.stateId = SdkSidecarComputePurchaseFailed
        screen.purchase.moneyMovedId = SdkSidecarComputeMoneyNo
        screen.purchase.errorId = SdkSidecarComputeErrorOwnStorage
        #expect(TeamPlanWords.said(screen).why == words)
    }

    // MARK: the storage that is included

    @Test func theStorageIsSaidOnlyWhereSeatsIncludeSome() {
        #expect(TeamPlanWords.storage(0) == nil)
        let thirty = sidecarText("team_storage_included", sidecarSize(30_000_000_000))
        #expect(TeamPlanWords.storage(30_000_000_000) == thirty)
        #expect(TeamPlanWords.storage(30_000_000_000)?.contains("30") == true)
        var seats = TeamPlanScreen.Seats(paid: 3, used: 1, next: 3)
        #expect(TeamPlanWords.seats(seats, []).count == 1)
        seats.storageByteCount = 30_000_000_000
        #expect(TeamPlanWords.seats(seats, []).last == thirty)
    }

    /// More seats say what is included with them, and fewer from when on it is
    /// less and what that means. Nothing of it stays once the change is made.
    @Test func aChangeOfTheSeatsSaysWhatIsIncludedAfterIt() {
        let size = sidecarSize(50_000_000_000)
        var change = TeamPlanScreen.Change(
            stateId: SdkSidecarTeamStepConfirm, seats: 5, quoteId: "q", fromSeats: 4, amountNow: 645, currency: "usd",
            renewMillis: 1_800_000_000_000, storageByteCount: 50_000_000_000
        )
        let included = sidecarText("team_storage_included", size)
        #expect(TeamPlanWords.change(change, usedSeats: 4).last == included)
        change.amountNow = 0
        #expect(TeamPlanWords.change(change, usedSeats: 4).last == included)
        change.fromSeats = 6
        let date = ComputePlanWords.date(change.renewMillis)
        #expect(TeamPlanWords.change(change, usedSeats: 4).suffix(2) == [
            sidecarText("team_seats_stay", date), sidecarText("team_seats_storage_less", date, size),
        ])
        change.storageByteCount = 0
        #expect(TeamPlanWords.change(change, usedSeats: 4).last == sidecarText("team_seats_stay", date))
        change.storageByteCount = 50_000_000_000
        change.stateId = SdkSidecarTeamStepDone
        #expect(!TeamPlanWords.change(change, usedSeats: 4).joined().contains(size))
    }

    // MARK: a payment

    @Test func aPaymentThatTookNoMoneySaysSoFirst() {
        var screen = TeamPlanScreen()
        screen.purchase.stateId = SdkSidecarComputePurchaseFailed
        screen.purchase.moneyMovedId = SdkSidecarComputeMoneyNo
        screen.purchase.errorId = SdkSidecarTeamPlanErrorOtherTeam
        let said = TeamPlanWords.said(screen)
        #expect(said.money == sidecarText("compute_pay_not_charged"))
        #expect(said.why == sidecarText("team_plan_other_team"))
        #expect(!screen.isUnsettled)
        // the service's own words, for an error that the app has none for
        screen.purchase.errorId = "a newer one"
        screen.purchaseMessage = "The service says why."
        #expect(TeamPlanWords.said(screen).why == "The service says why.")
    }

    /// Nothing is sold beside a payment that may have taken money.
    @Test func aPaymentNobodyCanTellOfStaysOpen() {
        var screen = TeamPlanScreen()
        screen.purchase.stateId = SdkSidecarComputePurchaseFailed
        screen.purchase.moneyMovedId = SdkSidecarComputeMoneyUnknown
        screen.purchase.errorId = SdkSidecarComputeErrorUnanswered
        #expect(screen.isUnsettled)
        #expect(screen.isBuying)
        #expect(TeamPlanWords.said(screen).money == sidecarText("compute_pay_unknown"))
    }

    // MARK: the seats

    @Test func theSeatsSayWhatChangesAndWhoWaits() {
        var seats = TeamPlanScreen.Seats(paid: 5, used: 4, next: 5)
        #expect(TeamPlanWords.seats(seats, []).count == 1)
        seats.next = 4
        seats.waitingCount = 2
        let end = Int64(1_800_000_000_000)
        let ending = TeamPlanScreen.Subscription(
            marketId: "stripe", termId: SdkSidecarTeamTermMonth, seats: 5, nextSeats: 4, isRenewing: true, endMillis: end
        )
        let lines = TeamPlanWords.seats(seats, [ending])
        #expect(lines.count == 3)
        #expect(lines[1] == sidecarText("team_seats_from", ComputePlanWords.date(end), Int64(4)))
        #expect(lines[2] == sidecarText("team_seats_waiting", Int64(2)))
    }

    /// By their address and since when; two without one are told apart.
    @Test func whoWaitsForASeatIsNamed() {
        let since = Date(timeIntervalSince1970: 1_766_600_000)
        let day = sidecarText("team_seat_waiting_since", since.formatted(date: .abbreviated, time: .omitted))
        let known = TeamPlanScreen.Seats.Waiting(id: "a", email: "new@team.example", since: since)
        #expect(TeamPlanWords.waiting(known) == day)
        let unknown = TeamPlanScreen.Seats.Waiting(id: "0123456789", email: "", since: since)
        #expect(TeamPlanWords.waiting(unknown)?.hasSuffix(day) == true && TeamPlanWords.waiting(unknown) != day)
    }

    @Test func theSeatsAreSetOnlyWhereAReasonDoesNotForbidIt() {
        var seats = TeamPlanScreen.Seats(paid: 5, used: 4, next: 5, least: 3, most: 100)
        #expect(seats.range == 3...100)
        seats.addReasonId = SdkSidecarTeamReasonElsewhere
        #expect(seats.range == 3...5)
        seats.removeReasonId = SdkSidecarTeamReasonElsewhere
        #expect(seats.range == nil)
        // the same reason twice is said once
        #expect(TeamPlanWords.reasons(seats) == [sidecarText("compute_plan_change_there")])
        seats.addReasonId = SdkSidecarTeamReasonCheckout
        seats.removeReasonId = ""
        #expect(TeamPlanWords.reasons(seats).isEmpty)
    }

    /// An amount without a currency that the device knows is never a number.
    @Test func anAmountInAnUnknownCurrencyIsNotPaid() {
        var change = TeamPlanScreen.Change(
            stateId: SdkSidecarTeamStepConfirm, seats: 6, fromSeats: 5, amountNow: 98_765, currency: "zzq"
        )
        #expect(!TeamPlanWords.isPriced(change))
        let words = TeamPlanWords.change(change, usedSeats: 5).joined() + TeamPlanWords.confirm(change)
        #expect(!words.contains("98") && !words.contains("765"))
        change.currency = "usd"
        #expect(TeamPlanWords.isPriced(change))
    }

    @Test func seatsForEverybodyAreOfferedOnlyWhereTheyCanBeBought() {
        var seats = TeamPlanScreen.Seats(paid: 5, used: 5, next: 5, waitingCount: 2, neededSeats: 7, least: 3, most: 100)
        #expect(seats.canSeatEverybody)
        seats.most = 6
        #expect(!seats.canSeatEverybody)
        seats.most = 100
        seats.addReasonId = SdkSidecarTeamReasonPaymentDue
        #expect(!seats.canSeatEverybody)
    }

    @Test func aChangeSaysWhatItCostsBeforeItIsMade() {
        var change = TeamPlanScreen.Change(
            stateId: SdkSidecarTeamStepConfirm, seats: 6, quoteId: "q", fromSeats: 5, amountNow: 645, currency: "usd",
            renewMillis: 1_800_000_000_000
        )
        let charge = TeamPlanWords.money(645, currency: "usd")
        #expect(TeamPlanWords.change(change, usedSeats: 5).contains { $0.contains(charge) })
        #expect(TeamPlanWords.confirm(change).contains(charge))
        change.amountNow = 0
        #expect(TeamPlanWords.change(change, usedSeats: 5).contains(sidecarText("team_seats_no_charge")))
        #expect(!TeamPlanWords.confirm(change).contains(charge))
        // fewer seats never say that something is charged
        change.seats = 4
        #expect(TeamPlanWords.confirm(change) == sidecarText("team_seats_remove"))
        #expect(!TeamPlanWords.change(change, usedSeats: 4).contains(sidecarText("team_seats_no_charge")))
    }

    @Test func aRefusedChangeSaysWhy() {
        var change = TeamPlanScreen.Change(stateId: SdkSidecarTeamStepFailed, seats: 2, fromSeats: 5)
        change.refusal = TeamRefusal(id: SdkSidecarTeamPlanErrorInUse, message: "")
        #expect(TeamPlanWords.change(change, usedSeats: 4) == [sidecarText("team_seats_in_use", Int64(4))])
        change.refusal = TeamRefusal(id: SdkSidecarTeamPlanErrorTooFew, message: "")
        change.minSeats = 3
        #expect(TeamPlanWords.change(change, usedSeats: 4) == [sidecarText("team_seats_too_few", Int64(3))])
    }

    /// The smallest unit isn't a hundredth everywhere.
    @Test func anAmountIsReadInItsOwnCurrency() {
        let english = Locale(identifier: "en_US")
        #expect(TeamPlanWords.money(645, currency: "usd", locale: english) == "$6.45")
        #expect(TeamPlanWords.money(645, currency: "jpy", locale: english) == "¥645")
    }

    @Test func whoWaitsForASeatIsNotToldThatTheyAreIn() {
        var screen = TeamJoinScreen()
        #expect(screen.joinedWords == sidecarText("team_join_done"))
        screen.isWaitingForSeat = true
        #expect(screen.joinedWords == sidecarText("team_seat_waiting_self"))
        screen.wasMember = true
        #expect(screen.joinedWords == sidecarText("team_seat_waiting_self"))
        screen.isWaitingForSeat = false
        #expect(screen.joinedWords == sidecarText("team_invitation_already_member"))
    }
    private func invitation(
        isAccepted: Bool = false, expiresAt: Date? = nil, nameChangedAt: Date? = nil
    ) -> TeamJoinScreen.Invitation {
        .init(
            stateId: SdkSidecarTeamInvitationReady, teamName: "Team", roleId: SdkSidecarTeamRoleMember,
            inviterEmail: "", expiresAt: expiresAt, nameChangedAt: nameChangedAt, isAccepted: isAccepted, errorId: ""
        )
    }

    @Test func anInvitationSaysWhetherItWasUsedAndWhetherTheNameIsNew() {
        let at = Date(timeIntervalSince1970: 1_800_000_000), day = at.formatted(date: .abbreviated, time: .omitted)
        #expect(TeamInvitationWords.standing(invitation(isAccepted: true, expiresAt: at))
            == sidecarText("team_invitation_accepted"))
        #expect(TeamInvitationWords.standing(invitation(expiresAt: at)) == sidecarText("team_invitation_until", day))
        #expect(TeamInvitationWords.nameChanged(invitation()) == nil)
        #expect(TeamInvitationWords.nameChanged(invitation(nameChangedAt: at))
            == sidecarText("team_invitation_name_changed", day))
    }

    /// Join's own refusals say the same, and what isn't about the invitation
    /// isn't said to be.
    @Test func whyAnInvitationIsRefusedIsSaidByItsName() {
        #expect(TeamInvitationWords.refusal(SdkSidecarTeamErrorInviteOtherEmail)
            == sidecarText("team_invitation_other_email"))
        #expect(TeamInvitationWords.refusal("newer") == sidecarText("team_invitation_failed"))
        #expect(TeamInvitationWords.refused(SdkSidecarTeamErrorChanged) == nil)
    }
}
