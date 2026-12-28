//
//  TeamPlanWords.swift
//  URnetwork
//
//  What the page of the Team plan and its seats says (DESIGN-UI A4, TM1), by
//  the sdk's constants. A price is the store's or the service's and never one
//  written here, and a payment is told as a compute plan's is.
//

import Foundation
import URnetworkSdk

enum TeamPlanWords {
    static func term(_ termId: String) -> String {
        termId == SdkSidecarTeamTermYear ? sidecarText("yearly") : sidecarText("monthly")
    }

    /// What a term costs. Where a store bills the first seats already, only the
    /// others are sold.
    static func price(_ term: TeamPlanScreen.Term) -> String {
        let first = sidecarText("team_plan_first_seats", term.firstSeats)
        guard term.storePrice.isEmpty else {
            // the store's own words, with no other price beside them
            return KitRules.facts([term.storePrice, first]) ?? term.storePrice
        }
        let further = KitRules.facts([
            ComputePlanWords.money(term.seatNanoUsd), sidecarText("team_plan_further_seat"),
        ])
        guard 0 < term.firstSeats else { return further ?? "" }
        return [KitRules.facts([ComputePlanWords.money(term.firstSeatsNanoUsd), first]), further]
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    /// The storage that all paid seats include together, nil where they include
    /// none.
    static func storage(_ byteCount: Int64) -> String? {
        0 < byteCount ? sidecarText("team_storage_included", sidecarSize(byteCount)) : nil
    }

    /// Nil for a note of a newer sdk.
    static func note(_ note: TeamPlanScreen.Note) -> String? {
        let amount = ComputePlanWords.money(note.nanoUsd)
        switch note.noteId {
        case SdkSidecarTeamNoteBecomesTeam:
            return sidecarText("team_plan_becomes_team")
        case SdkSidecarTeamNoteTransferStops:
            return 0 < note.nanoUsd
                ? sidecarText("team_plan_transfer_stops_month", amount) : sidecarText("team_plan_transfer_stops")
        case SdkSidecarTeamNoteTransferBilled:
            return sidecarText("team_plan_transfer_billed", amount)
        case SdkSidecarTeamNoteProEnds:
            return 0 < note.nanoUsd
                ? sidecarText("team_plan_pro_ends", amount) : sidecarText("team_plan_pro_ends_no_amount")
        case SdkSidecarTeamNoteProGoesOn:
            return sidecarText("team_plan_pro_goes_on", amount)
        case SdkSidecarTeamNoteProBeside:
            return sidecarText("team_plan_pro_beside")
        default:
            return nil
        }
    }

    /// Where a subscription is changed or ended, nil for a market without
    /// words.
    static func market(_ marketId: String) -> String? {
        switch marketId {
        case "apple": return ComputePlanWords.market("app_store")
        case "google": return ComputePlanWords.market("google_play")
        default: return ComputePlanWords.market(marketId)
        }
    }

    static func end(of subscription: TeamPlanScreen.Subscription) -> String? {
        guard subscription.endMillis != 0 else { return nil }
        let date = ComputePlanWords.date(subscription.endMillis)
        return subscription.isRenewing ? sidecarText("compute_tier_renews", date) : sidecarText("site_sub_ends_on", date)
    }

    // MARK: the button and the payment

    /// Its act, with the price it charges and how often.
    static func button(_ button: ComputePlansScreen.Button, termId: String = "") -> String {
        let act: String
        switch button.actId {
        case SdkSidecarComputeActPlan: act = sidecarText("team_plan_buy")
        case SdkSidecarTeamActSeats: act = sidecarText("team_seats_add")
        case SdkSidecarTeamActMove: act = String(localized: "Continue")
        default: return ComputePlanWords.button(button, sheetId: "")
        }
        let price = !button.storePrice.isEmpty
            ? button.storePrice : button.nanoUsd == 0 ? "" : ComputePlanWords.money(button.nanoUsd)
        return KitRules.facts([act, price, price.isEmpty || termId.isEmpty ? nil : term(termId)]) ?? act
    }

    /// The page says all that the person should know before they pay. Nobody
    /// pays beside a note of a newer sdk.
    static func isTold(_ screen: TeamPlanScreen) -> Bool {
        screen.notes.allSatisfy { note($0) != nil }
    }

    /// Why nothing can be bought, nil for what the page says already.
    static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamReasonComingSoon: return sidecarText("coming_soon")
        case SdkSidecarTeamReasonElsewhere: return sidecarText("compute_plan_change_there")
        case SdkSidecarComputeReasonOwnStorage: return sidecarText("plan_own_storage")
        case SdkSidecarComputeReasonNotSoldHere: return sidecarText("compute_plan_not_here")
        case SdkSidecarComputeReasonBetaBuild: return sidecarText("compute_plan_test_build")
        default: return nil
        }
    }

    /// Whether the payment took money comes first, then why it stands there.
    static func said(_ screen: TeamPlanScreen) -> ComputePlanWords.Said {
        guard screen.purchase.stateId != SdkSidecarComputePurchaseDone else {
            return .init(money: sidecarText("compute_pay_on", sidecarText("account_team")))
        }
        return ComputePlanWords.said(screen.purchase) { errorId in
            guard !errorId.isEmpty else { return nil }
            return error(errorId, minSeats: screen.buySeatsLeast, usedSeats: screen.seats?.used ?? 0)
                ?? ComputePlanWords.error(errorId)
                ?? TeamRefusal(id: errorId, message: screen.purchaseMessage)?.words
        }
    }

    // MARK: the seats

    /// The seats that are taken, then how many there will be, and who waits.
    static func seats(_ seats: TeamPlanScreen.Seats, _ subscriptions: [TeamPlanScreen.Subscription]) -> [String] {
        var lines = [sidecarText("team_seats_used", seats.used, seats.paid)]
        if seats.next != seats.paid,
           let end = subscriptions.first(where: { $0.nextSeats != $0.seats })?.endMillis, end != 0 {
            lines.append(sidecarText("team_seats_from", ComputePlanWords.date(end), seats.next))
        }
        if 0 < seats.waitingCount {
            lines.append(sidecarText("team_seats_waiting", seats.waitingCount))
        }
        return lines + [storage(seats.storageByteCount)].compactMap { $0 }
    }

    /// Which person it is where there is no address, and since when they wait.
    static func waiting(_ person: TeamPlanScreen.Seats.Waiting) -> String? {
        KitRules.facts([
            TeamWords.personId(person.email, id: person.id),
            person.since.map { sidecarText("team_seat_waiting_since", $0.formatted(date: .abbreviated, time: .omitted)) },
        ])
    }

    /// Why none can be added or removed, each said once. That the button sells
    /// them needs no words.
    static func reasons(_ seats: TeamPlanScreen.Seats) -> [String] {
        [seats.addReasonId, seats.removeReasonId].map(seatsReason).reduce(into: []) { words, reason in
            if let reason, !words.contains(reason) {
                words.append(reason)
            }
        }
    }

    private static func seatsReason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamReasonElsewhere: return sidecarText("compute_plan_change_there")
        case SdkSidecarTeamReasonFixed: return sidecarText("team_plan_from_before")
        case SdkSidecarTeamReasonInStore: return sidecarText("team_plan_in_store")
        case SdkSidecarTeamReasonLeast: return sidecarText("team_plan_least")
        case SdkSidecarTeamReasonComingSoon: return sidecarText("coming_soon")
        case SdkSidecarTeamReasonUnread: return sidecarText("team_plan_failed")
        case SdkSidecarComputeReasonOwnStorage: return sidecarText("plan_own_storage")
        default: return nil
        }
    }

    /// What the change does and costs, or what came of it. `usedSeats` are
    /// those that members hold now.
    static func change(_ change: TeamPlanScreen.Change, usedSeats: Int64) -> [String] {
        let renewal = ComputePlanWords.date(change.renewMillis)
        switch change.stateId {
        case SdkSidecarTeamStepDone:
            return [
                change.isAdding
                    ? sidecarText("team_seats_now", change.seats) : sidecarText("team_seats_from", renewal, change.seats),
            ]
        case SdkSidecarTeamStepFailed:
            let words = change.refusal.flatMap {
                error($0.id, minSeats: change.minSeats, usedSeats: usedSeats) ?? $0.words
            }
            return [words ?? String(localized: "Try again")]
        default:
            let after = sidecarText("team_seats_after", change.seats)
            guard change.isAdding else {
                // what lies above it costs credit from then on
                let less = 0 < change.storageByteCount
                    ? sidecarText("team_seats_storage_less", renewal, sidecarSize(change.storageByteCount)) : nil
                return [after, sidecarText("team_seats_stay", renewal), less].compactMap { $0 }
            }
            let storage = [storage(change.storageByteCount)].compactMap { $0 }
            guard 0 < change.amountNow else { return [after, sidecarText("team_seats_no_charge")] + storage }
            guard isPriced(change) else { return [after, sidecarText("team_change_not_shown")] }
            return [
                after, sidecarText("team_seats_charge_now", charge(change)), sidecarText("team_seats_renewal", renewal),
            ] + storage
        }
    }

    /// The button that makes the change.
    static func confirm(_ change: TeamPlanScreen.Change) -> String {
        guard change.isAdding else { return sidecarText("team_seats_remove") }
        guard isPriced(change) else { return sidecarText("team_seats_add") }
        return 0 < change.amountNow
            ? sidecarText("team_seats_pay", charge(change)) : String(localized: "Continue")
    }

    /// How many digits a currency that this device doesn't know has can't be
    /// told, so its amount is never written, and nobody pays it here.
    static func isPriced(_ change: TeamPlanScreen.Change) -> Bool {
        change.amountNow == 0 || Locale.isoCurrencyCodes.contains(change.currency.uppercased())
    }

    private static func charge(_ change: TeamPlanScreen.Change) -> String {
        money(change.amountNow, currency: change.currency)
    }

    /// From an amount in the currency's smallest unit, which isn't a hundredth
    /// everywhere.
    static func money(_ amount: Int64, currency: String, locale: Locale = .current) -> String {
        let code = currency.uppercased()
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = code
        let digits = max(0, formatter.maximumFractionDigits)
        return (Decimal(amount) / pow(Decimal(10), digits))
            .formatted(.currency(code: code).precision(.fractionLength(digits)).locale(locale))
    }

    /// Why a payment or a change didn't go through, nil for one without words
    /// of its own here.
    private static func error(_ errorId: String, minSeats: Int64, usedSeats: Int64) -> String? {
        switch errorId {
        case SdkSidecarTeamPlanErrorOtherTeam: return sidecarText("team_plan_other_team")
        case SdkSidecarTeamPlanErrorInUse: return sidecarText("team_seats_in_use", usedSeats)
        case SdkSidecarTeamPlanErrorTooFew: return sidecarText("team_seats_too_few", minSeats)
        case SdkSidecarTeamPlanErrorTooMany: return sidecarText("team_seats_too_many")
        case SdkSidecarTeamPlanErrorBusy: return sidecarText("team_seats_busy")
        case SdkSidecarTeamPlanErrorSeatsMoved, SdkSidecarTeamPlanErrorQuoteOld:
            return sidecarText("team_seats_changed")
        case SdkSidecarTeamPlanErrorPayment: return sidecarText("team_seats_refused")
        case SdkSidecarComputeErrorNotKept: return sidecarText("compute_pay_not_kept")
        default: return nil
        }
    }
}
