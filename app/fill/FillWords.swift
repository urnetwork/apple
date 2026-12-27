//
//  FillWords.swift
//  URnetworkFill
//
//  The extension's words, from a small string table of its own (Fill.xcstrings,
//  which the localizations repo generates, keyed by the shared key id as the
//  app's Sidecar table is): the app's whole table would take much of the memory
//  that the system gives an extension.
//

import Foundation
import URnetworkFillSdk

/// The words of the shared key `id`. An id is written out where it is used, so
/// that a test finds the ones the table lacks (test-fill-extension_test.go).
func fillText(_ id: String, _ arguments: CVarArg...) -> String {
    let own = fillFormat(id, in: .main)
    let english = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
    let format = own ?? english.flatMap { fillFormat(id, in: $0) } ?? id
    return arguments.isEmpty ? format : String(format: format, locale: .current, arguments: arguments)
}

private func fillFormat(_ id: String, in bundle: Bundle) -> String? {
    // no word is this, so it says that there is none
    let none = "\u{1}"
    let format = bundle.localizedString(forKey: id, value: none, table: "Fill")
    return format == none ? nil : format
}

enum FillWords {
    /// What the system's prompt says. On a Mac it goes on from "URnetwork is
    /// trying to".
    static func reason(site: String) -> String {
        site.isEmpty ? fillText("fill_unlock_reason") : fillText("fill_unlock_reason_site", site)
    }

    static func title(_ page: FillShown) -> String {
        switch page.stateId {
        case FillkitStateSignUp:
            return page.site.isEmpty ? fillText("fill_new_login") : fillText("fill_new_login_for", page.site)
        case FillkitStatePasskey:
            return fillText("fill_passkey_title", page.site)
        case FillkitStateSave:
            return page.site.isEmpty ? fillText("fill_save_title") : fillText("fill_save_title_for", page.site)
        case FillkitStateReady:
            return fillText("fill_ready_title")
        case FillkitStateList:
            return page.site.isEmpty ? fillText("fill_choose_address") : fillText("fill_choose_login", page.site)
        default:
            return page.site
        }
    }

    /// The sentence of a page that has nothing to choose, nil for the others.
    static func message(_ page: FillShown) -> String? {
        switch page.stateId {
        case FillkitStateLocked:
            return page.isUnlocking ? nil : fillText("fill_locked")
        case FillkitStateNotSetUp:
            return fillText("fill_not_set_up")
        case FillkitStateNoSite:
            return fillText("fill_no_site")
        case FillkitStateUnsupported:
            return page.site.isEmpty ? fillText("fill_passkey_unsupported") : fillText("fill_passkey_unsupported_by", page.site)
        case FillkitStateApprovalKey:
            return fillText("fill_passkey_approval", page.site)
        case FillkitStateReady:
            return fillText("fill_ready_body")
        default:
            return nil
        }
    }

    static func problem(_ problemId: String) -> String? {
        switch problemId {
        case "", FillkitProblemUnlockCanceled: return nil
        case FillkitProblemUnlockLocked: return fillText("fill_problem_locked_out")
        case FillkitProblemNotSaved: return fillText("fill_problem_not_saved")
        case FillkitProblemFull: return fillText("fill_problem_full")
        case FillkitProblemNoUsername: return fillText("fill_problem_no_username")
        case FillkitProblemNoPassword: return fillText("fill_problem_no_password")
        case FillkitProblemLoginGone: return fillText("fill_problem_login_gone")
        default: return fillText("fill_problem_unlock")
        }
    }

    /// Why the list is empty.
    static func empty(_ page: FillShown) -> String? {
        switch page.emptyId {
        case FillkitEmptyNothing:
            return page.site.isEmpty ? fillText("fill_none") : fillText("fill_none_for", page.site)
        case FillkitEmptySearch: return fillText("fill_search_none")
        default: return nil
        }
    }

    /// What a row fills, beside its account. A password needs no word.
    static func kind(_ kindId: String) -> String? {
        switch kindId {
        case FillkitRowPasskey: return fillText("fill_kind_passkey")
        case FillkitRowCode: return fillText("fill_kind_code")
        case FillkitRowNewAddress: return fillText("fill_kind_new_address")
        case FillkitRowNewLogin: return fillText("fill_new_login")
        default: return nil
        }
    }

    static func icon(_ kindId: String) -> String {
        switch kindId {
        case FillkitRowPasskey: return "person.badge.key"
        case FillkitRowCode: return "number"
        case FillkitRowAddress: return "envelope"
        case FillkitRowNewAddress, FillkitRowNewLogin: return "plus"
        default: return "key"
        }
    }
}
