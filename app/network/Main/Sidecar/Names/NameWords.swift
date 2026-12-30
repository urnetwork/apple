//
//  NameWords.swift
//  URnetwork
//
//  What the pages about a network's name say, by the sdk's ids
//  (sidecar_name_ids.go). No word here says that a name is verified: it is
//  claimed with an X account, or a person decided about it.
//

import Foundation
import URnetworkSdk

enum NameWords {
    /// A day, as the person writes one.
    static func day(_ at: Date?) -> String {
        at?.formatted(date: .long, time: .omitted) ?? ""
    }

    /// In a sentence, with a direction of its own.
    static func name(_ name: String) -> String { sidecarName(name) }

    static var read: KitReadWords {
        .page(empty: "", failed: String(localized: "Couldn't load. Check your connection and try again."))
    }

    /// A page to open in the browser, nil for an address that is no page.
    static func page(_ address: String) -> URL? {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host?.isEmpty == false else { return nil }
        return url
    }

    // MARK: the name

    static func binding(_ screen: NamePageScreen) -> String? {
        switch screen.bindingId {
        case SdkSidecarNameBindingX:
            return screen.handle.isEmpty
                ? sidecarText("name_claimed_with_x")
                : sidecarText("name_claimed_with_x_handle", sidecarAddress(screen.handle))
        case SdkSidecarNameBindingDecision: return sidecarText("name_decided")
        default: return nil
        }
    }

    // MARK: a claim

    /// Nil for a state that this build has no words for.
    static func claim(_ claim: NamePageScreen.Claim) -> String? {
        let name = name(claim.name)
        switch claim.stateId {
        case SdkSidecarNameClaimWaiting: return sidecarText("name_claim_waiting", name, day(claim.moveAt))
        case SdkSidecarNameClaimPerson: return sidecarText("name_claim_person", name)
        case SdkSidecarNameClaimMoved: return sidecarText("name_claim_moved", name)
        case SdkSidecarNameClaimLapsed: return sidecarText("name_claim_lapsed", name)
        case SdkSidecarNameClaimCancelled: return sidecarText("name_claim_cancelled", name)
        case SdkSidecarNameClaimRefused: return sidecarText("name_claim_refused", name)
        default: return nil
        }
    }

    /// Why; nil for nothing to say. One that this build doesn't know is said all
    /// the same.
    static func reason(_ reasonId: String, retryAt: Date? = nil) -> String? {
        switch reasonId {
        case SdkSidecarNameReasonNone: return nil
        case SdkSidecarNameReasonXNew: return sidecarText("name_reason_x_new")
        case SdkSidecarNameReasonXParody: return sidecarText("name_reason_x_parody")
        case SdkSidecarNameReasonOtherX: return sidecarText("name_reason_other_x")
        case SdkSidecarNameReasonSameX: return sidecarText("name_reason_same_x")
        case SdkSidecarNameReasonDecided: return sidecarText("name_reason_decided")
        case SdkSidecarNameReasonOpenCase: return sidecarText("name_reason_open_case")
        case SdkSidecarNameReasonBrand: return sidecarText("name_reason_brand")
        case SdkSidecarNameReasonObjected: return sidecarText("name_reason_objected")
        case SdkSidecarNameReasonPaused: return sidecarText("name_reason_paused")
        case SdkSidecarNameReasonShort: return sidecarText("name_reason_short")
        case SdkSidecarNameReasonShape: return sidecarText("name_reason_shape")
        case SdkSidecarNameReasonReserved: return sidecarText("name_reason_reserved")
        case SdkSidecarNameReasonReleased: return sidecarText("name_reason_released", day(retryAt))
        case SdkSidecarNameReasonLimit: return sidecarText("name_reason_limit", day(retryAt))
        case SdkSidecarNameReasonClaimOpen: return sidecarText("name_reason_claim_open")
        case SdkSidecarNameReasonOtherClaim: return sidecarText("name_reason_other_claim")
        case SdkSidecarNameReasonStanding: return sidecarText("name_reason_standing")
        case SdkSidecarNameReasonXRenamed: return sidecarText("name_reason_x_renamed")
        case SdkSidecarNameReasonXGone: return sidecarText("name_reason_x_gone")
        case SdkSidecarNameReasonXUnread: return sidecarText("name_reason_x_unread")
        case SdkSidecarNameReasonRefused: return sidecarText("name_reason_refused")
        case SdkSidecarNameReasonHandedOver: return sidecarText("name_reason_handed_over")
        case SdkSidecarNameReasonTime: return sidecarText("name_reason_time")
        default: return sidecarText("name_reason_other")
        }
    }

    /// What a claim would do, a sentence each.
    static func offer(_ offer: NamePageScreen.Offer) -> [String] {
        let name = name(offer.name)
        let outcome: String
        switch offer.outcomeId {
        case SdkSidecarNameOfferFree: outcome = sidecarText("name_offer_free", name)
        case SdkSidecarNameOfferHeld: outcome = sidecarText("name_offer_held", name, day(offer.moveAt))
        case SdkSidecarNameOfferPerson: outcome = sidecarText("name_offer_person", name)
        case SdkSidecarNameOfferMine: outcome = sidecarText("name_offer_mine", name)
        default:
            outcome = offer.name.isEmpty
                ? sidecarText("name_offer_no_name", sidecarAddress(offer.handle)) : sidecarText("name_offer_no", name)
        }
        return [
            outcome,
            reason(offer.reasonId, retryAt: offer.retryAt),
            offer.currentName.isEmpty ? nil : sidecarText("name_offer_gives_up", self.name(offer.currentName)),
        ].compactMap { $0 }
    }

    static func claimLabel(_ offer: NamePageScreen.Offer) -> String {
        offer.outcomeId == SdkSidecarNameOfferPerson
            ? sidecarText("name_offer_claim_person", name(offer.name)) : sidecarText("name_offer_claim", name(offer.name))
    }

    // MARK: a claim on the network's own name

    /// What happens and when, a sentence each. What stays is said apart.
    static func notice(_ notice: NamePageScreen.Notice) -> [String] {
        let person = notice.stateId != SdkSidecarNameClaimWaiting
        return [
            sidecarText("name_notice_x"),
            person
                ? sidecarText(notice.isObjected ? "name_notice_objected" : "name_notice_person")
                : sidecarText("name_notice_waiting", day(notice.moveAt)),
            person ? nil : daysLeft(notice.daysLeft),
            notice.nextName.isEmpty ? nil : sidecarText("name_notice_next", name(notice.nextName)),
        ].compactMap { $0 }
    }

    static func daysLeft(_ days: Int64) -> String? {
        switch days {
        case ..<1: return nil
        case 1: return sidecarText("name_notice_day")
        default: return sidecarText("name_notice_days", days.formatted())
        }
    }

    static func stays(_ notice: NamePageScreen.Notice) -> [String] {
        [
            notice.labelHost.isEmpty
                ? sidecarText("name_notice_stays_no_host")
                : sidecarText("name_notice_stays", sidecarAddress(notice.labelHost)),
            notice.addressHost.isEmpty ? nil : sidecarText("name_notice_address", sidecarAddress(notice.addressHost)),
        ].compactMap { $0 }
    }

    // MARK: the public address

    static func address(_ address: NamePageScreen.Address) -> String? {
        let state: String?
        switch address.stateId {
        case SdkSidecarNameAddressOff: state = sidecarText("name_address_off")
        case SdkSidecarNameAddressOpening: state = sidecarText("name_address_opening")
        case SdkSidecarNameAddressOn: state = sidecarText("name_address_on")
        case SdkSidecarNameAddressRetiring: state = sidecarText("name_address_retiring", day(address.until))
        case SdkSidecarNameAddressWaiting: state = sidecarText("name_address_waiting", day(address.until))
        case SdkSidecarNameAddressNever: state = sidecarText("name_address_never")
        default: state = nil
        }
        let lines = [state, address.hasNoMail ? sidecarText("name_address_no_mail") : nil].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: a case

    static func kind(_ kindId: String) -> String? {
        switch kindId {
        case SdkSidecarNameCaseX: return sidecarText("name_case_kind_x_claim")
        case SdkSidecarNameCaseRights: return sidecarText("name_case_kind_rights")
        case SdkSidecarNameCaseReport: return sidecarText("name_case_kind_report")
        default: return nil
        }
    }

    /// Over the first entry of a stage, where the case is long enough for
    /// headings; nil for a stage that this build has no words for.
    static func heading(_ entry: NameCaseScreen.Entry, sizeId: String) -> String? {
        guard entry.startsStage, sizeId != SdkSidecarNameSizeSmall else { return nil }
        switch entry.stageId {
        case SdkSidecarNameStageClaim: return sidecarText("name_case_stage_claim")
        case SdkSidecarNameStageAnswer: return sidecarText("name_case_stage_answer")
        case SdkSidecarNameStageDecision: return sidecarText("name_case_stage_decision")
        case SdkSidecarNameStageAppeal: return sidecarText("name_case_stage_appeal")
        default: return nil
        }
    }

    /// Where it is, with the day that goes with it; nil for a state that this
    /// build has no words for.
    static func state(_ stateId: String, isHolder: Bool, answerBy: Date?, decideBy: Date?) -> String? {
        switch stateId {
        case SdkSidecarNameCaseChecking: return sidecarText("name_case_state_checking")
        case SdkSidecarNameCaseIncomplete: return sidecarText("name_case_state_incomplete", day(answerBy))
        case SdkSidecarNameCaseAnswering:
            return isHolder
                ? sidecarText("name_case_state_answering_you", day(answerBy))
                : sidecarText("name_case_state_answering", day(answerBy))
        case SdkSidecarNameCaseDeciding:
            return decideBy == nil ? nil : sidecarText("name_case_state_deciding", day(decideBy))
        case SdkSidecarNameCaseDecided: return sidecarText("name_case_state_decided")
        case SdkSidecarNameCaseAppealed: return sidecarText("name_case_state_appealed")
        case SdkSidecarNameCaseClosed: return sidecarText("name_case_state_closed")
        default: return nil
        }
    }

    /// A row of the list. One that waits for the person says that alone.
    static func row(_ row: NamePageScreen.CaseRow) -> String? {
        KitRules.facts([
            kind(row.kindId),
            row.isWaiting
                ? nil
                : state(
                    row.stateId, isHolder: row.roleId == SdkSidecarNameCaseRoleHolder, answerBy: row.answerBy,
                    decideBy: nil
                ),
        ])
    }

    static func ground(_ groundId: String, mark: String, office: String, number: String) -> String? {
        switch groundId {
        case SdkSidecarNameGroundRegistered:
            return sidecarText("name_case_ground_registered", name(mark), name(office), sidecarAddress(number))
        case SdkSidecarNameGroundUnregistered: return sidecarText("name_case_ground_unregistered", name(mark))
        case SdkSidecarNameGroundLikeness: return sidecarText("name_case_ground_likeness")
        default: return nil
        }
    }

    static func by(_ byId: String) -> String {
        switch byId {
        case SdkSidecarNameCaseByYou: return sidecarText("name_case_by_you")
        case SdkSidecarNameCaseByTeam: return sidecarText("name_case_by_team")
        default: return sidecarText("name_case_by_other_side")
        }
    }

    /// What an entry is, nil for a message, which says it all itself.
    static func entry(_ kindId: String) -> String? {
        switch kindId {
        case SdkSidecarNameCaseEntryOpened: return sidecarText("name_case_entry_opened")
        case SdkSidecarNameCaseEntryAsk: return sidecarText("name_case_entry_ask")
        case SdkSidecarNameCaseEntryNotice: return sidecarText("name_case_entry_notice")
        case SdkSidecarNameCaseEntryAnswer: return sidecarText("name_case_entry_answer")
        case SdkSidecarNameCaseEntryObjection: return sidecarText("name_case_entry_objection")
        case SdkSidecarNameCaseEntryExtended: return sidecarText("name_case_entry_extended")
        case SdkSidecarNameCaseEntryWithdrawn: return sidecarText("name_case_entry_withdrawn")
        case SdkSidecarNameCaseEntryFrozen: return sidecarText("name_case_entry_frozen")
        case SdkSidecarNameCaseEntryHidden: return sidecarText("name_case_entry_hidden")
        case SdkSidecarNameCaseEntryShown: return sidecarText("name_case_entry_shown")
        case SdkSidecarNameCaseEntryMoved: return sidecarText("name_case_entry_moved")
        default: return nil
        }
    }

    static func decision(_ outcomeId: String) -> String? {
        switch outcomeId {
        case SdkSidecarNameDecisionUpheld: return sidecarText("name_case_decision_upheld")
        case SdkSidecarNameDecisionRefused: return sidecarText("name_case_decision_refused")
        case SdkSidecarNameDecisionDismissed: return sidecarText("name_case_decision_dismissed")
        case SdkSidecarNameDecisionRename: return sidecarText("name_case_decision_rename")
        case SdkSidecarNameDecisionReversed: return sidecarText("name_case_decision_reversed")
        default: return nil
        }
    }

    // MARK: the forms

    static func ground(_ groundId: String) -> (label: String, line: String)? {
        switch groundId {
        case SdkSidecarNameGroundRegistered:
            return (sidecarText("name_rights_ground_registered"), sidecarText("name_rights_registered_line"))
        case SdkSidecarNameGroundUnregistered:
            return (sidecarText("name_rights_ground_unregistered"), sidecarText("name_rights_unregistered_line"))
        case SdkSidecarNameGroundLikeness:
            return (sidecarText("name_rights_ground_likeness"), sidecarText("name_rights_likeness_line"))
        default: return nil
        }
    }

    static func category(_ categoryId: String) -> String? {
        switch categoryId {
        case SdkSidecarNameReportImpersonation: return sidecarText("name_report_impersonation")
        case SdkSidecarNameReportPhishing: return sidecarText("name_report_phishing")
        case SdkSidecarNameReportHate: return sidecarText("name_report_hate")
        case SdkSidecarNameReportOther: return sidecarText("name_report_other")
        default: return nil
        }
    }

    // MARK: what went wrong

    /// Nil for nothing. One that this build doesn't know is said all the same.
    static func error(_ errorId: String, retryAt: Date? = nil) -> String? {
        switch errorId {
        case SdkSidecarNameErrorNone: return nil
        case SdkSidecarNameErrorOffline: return sidecarText("name_error_offline")
        case SdkSidecarNameErrorUnknown: return sidecarText("name_error_unknown")
        case SdkSidecarNameErrorChanged: return sidecarText("name_error_changed")
        // a claim that is refused for it has the reason's id
        case SdkSidecarNameReasonClaimOpen: return sidecarText("name_error_claim_open")
        case SdkSidecarNameErrorNotAllowed: return sidecarText("name_error_not_allowed")
        case SdkSidecarNameErrorXOff: return sidecarText("name_error_x_off")
        case SdkSidecarNameErrorXCancelled: return sidecarText("name_error_x_cancelled")
        case SdkSidecarNameErrorXFailed: return sidecarText("name_error_x_failed")
        case SdkSidecarNameErrorNotStartedHere: return sidecarText("name_error_not_started_here")
        case SdkSidecarNameErrorExpired: return sidecarText("name_error_expired")
        case SdkSidecarNameErrorNameInvalid: return sidecarText("name_error_name_invalid")
        case SdkSidecarNameErrorNameTaken: return sidecarText("name_error_name_taken")
        case SdkSidecarNameErrorNameSame: return sidecarText("name_error_name_same")
        case SdkSidecarNameErrorSettled: return sidecarText("name_error_settled")
        case SdkSidecarNameErrorLimit where retryAt != nil: return sidecarText("name_error_limit", day(retryAt))
        case SdkSidecarNameErrorNoCase: return sidecarText("name_error_no_case")
        case SdkSidecarNameErrorLink: return sidecarText("name_error_link")
        case SdkSidecarNameErrorEmail: return sidecarText("name_error_email")
        case SdkSidecarNameErrorMissing: return sidecarText("name_error_missing")
        case SdkSidecarNameErrorLong: return sidecarText("name_error_long")
        case SdkSidecarNameErrorTooSoon: return sidecarText("name_error_too_soon")
        case SdkSidecarNameErrorUnavailable: return sidecarText("name_error_unavailable")
        default: return sidecarText("name_error_failed")
        }
    }
}
