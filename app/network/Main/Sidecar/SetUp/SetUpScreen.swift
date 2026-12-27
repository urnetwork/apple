//
//  SetUpScreen.swift
//  URnetwork
//
//  The first run of Burner, Bot and Storage as its page draws it, and what the
//  page says at each step: the same as on Android (SetUpScreen.kt). The sdk's
//  controller decides (sidecar_set_up_view_controller.go).
//

import Foundation

/// The sdk's ids (SdkSidecarSetUp…), which test-sidecar-foundation_test.go
/// holds to the sdk's own.
enum SetUpName {
    static let reading = "reading"
    /// what is set up here, and "Set up"
    static let intro = "intro"
    /// a Team whose Owner has to do it
    static let ownerFirst = "owner_first"
    static let words = "words"
    /// the network's first record is on its way, or the code
    static let working = "working"
    /// another device was first
    static let otherFirst = "other_first"
    static let done = "done"

    // whether the code that was shown counts
    static let codeNone = "none"
    static let codeOn = "on"
    static let codeOff = "off"
    /// signed, and not known yet: the words stay on the page until it is
    static let codeUnknown = "unknown"
    /// an Owner or admin has to approve it first
    static let codeApproval = "approval"

    // why a press changed nothing
    static let errorPresence = "presence"
    /// this computer has no way to ask who is there: the network is started, and
    /// the code is off
    static let errorNoUnlock = "no_unlock"
    static let errorOffline = "offline"
    static let errorSignIn = "sign_in"
    /// another URnetwork app or its browser extension on this computer keeps
    /// the account's sign-in where other programs read it
    static let errorHostStore = "host_store"
    static let errorFailed = "failed"
}

/// The 12 words of a recovery code. A secret: this page's memory has them, and
/// no description of what holds it.
struct SetUpWords: Equatable, CustomStringConvertible, CustomReflectable {
    let list: [String]

    /// Nil for none.
    init?(_ list: [String]) {
        guard !list.isEmpty else { return nil }
        self.list = list
    }

    var description: String { "secret" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

struct SetUpScreen {
    var version: Int64 = 0
    /// a SetUpName step
    var stateId = SetUpName.reading
    /// a SetUpName code, "" before the end
    var codeId = ""
    /// a SetUpName error, "" for none
    var errorId = ""
    /// the limit of the network that stopped it, in words, nil for none
    var limit: String?
    var isOffline = false
    /// while the page shows them
    var words: SetUpWords?
    /// this device is set up already, and the page is its code's
    var isCodeOnly = false
    /// an older code counts until the one shown here does
    var replacesCode = false
    /// also while one waits for approval that was made earlier
    var canCreateCode = false
    /// the network's store is this device's own, which nothing brings back
    var hasOwnStore = false
    /// the device that was first, "" while the server hasn't said its name
    var starterName = ""
    /// when the code that counts was made, nil where that isn't known
    var codeMadeAt: Date?

    /// The words go with the page, so it stays through a resize.
    var holdsOnceGiven: Bool { words != nil }

    /// The page has done its part, so the way out of it says so.
    var isEnded: Bool { stateId == SetUpName.done || stateId == SetUpName.otherFirst }

    /// Leaving takes words away that a person may have written down. Before the
    /// first set-up they count for nothing yet.
    var asksBeforeLeaving: Bool { stateId == SetUpName.words && isCodeOnly }

    /// "Set up" shows words first. Without any it sets up at once, so the
    /// device asks who holds it before.
    var setsUpAtOnce: Bool { stateId == SetUpName.intro && hasOwnStore }
}

// MARK: what it says

extension SetUpScreen {
    var title: String {
        isCodeOnly ? sidecarText("recovery_code") : sidecarText("set_up_title")
    }

    /// What the page says, the first of it read out as it changes.
    var lines: [String] {
        let lines: [String?]
        switch stateId {
        case SetUpName.reading:
            lines = []
        case SetUpName.intro:
            lines = [sidecarText("set_up_intro"), hasOwnStore ? Self.ownStorePlan : nil]
        case SetUpName.ownerFirst:
            lines = [sidecarText("set_up_owner_first")]
        case SetUpName.words:
            lines = [
                sidecarText("set_up_words"),
                hasOwnStore ? sidecarText("recovery_code_free_plan") : nil,
                // a member whose code counts at once may be here later than at
                // the first set-up, and that isn't known here
                !hasOwnStore && !isCodeOnly ? sidecarText("recovery_code_three_days") : nil,
                replacesCode ? sidecarText("recovery_code_old_until") : nil,
            ]
        case SetUpName.otherFirst:
            lines = [sidecarText("set_up_other_first")]
        case SetUpName.done:
            lines = [codeLine, replacesCode ? olderCodeLine : nil]
        default:
            lines = [sidecarText("sidecar_state_setting_up")]
        }
        return lines.compactMap { $0 }
    }

    /// Under the lines, in the quiet words.
    var notes: [String] {
        if stateId == SetUpName.done, let codeMadeAt {
            return [sidecarText("recovery_code_made", codeMadeAt.formatted(date: .abbreviated, time: .omitted))]
        }
        guard stateId == SetUpName.otherFirst else { return [] }
        return (starterName.isEmpty ? [] : [sidecarText("set_up_started_by", sidecarName(starterName))])
            + [sidecarText("set_up_not_yours")]
    }

    /// Beside "Create a new code": what becomes of the one that waits.
    var createNote: String? {
        canCreateCode && codeId == SetUpName.codeApproval ? sidecarText("recovery_code_waits_replace") : nil
    }

    /// What going without the words costs.
    var leavingLines: [String] {
        guard isCodeOnly else { return [sidecarText("set_up_later_text")] }
        return [sidecarText("recovery_code_leave"), sidecarText("recovery_code_leave_words")]
            + (replacesCode ? [sidecarText("recovery_code_old_stays")] : [])
    }

    /// Why the last press changed nothing, nil for nothing to say.
    var error: String? {
        if let limit { return limit }
        switch errorId {
        case "":
            return nil
        case SetUpName.errorPresence:
            return sidecarText("set_up_error_presence")
        case SetUpName.errorNoUnlock:
            return sidecarText("set_up_error_no_unlock")
        case SetUpName.errorOffline:
            // the page's own line for that stands under it already
            return isOffline ? nil : sidecarText("sidecar_state_no_connection")
        case SetUpName.errorSignIn:
            return sidecarText("set_up_error_sign_in")
        case SetUpName.errorHostStore:
            return sidecarText("set_up_error_host_store")
        default:
            return sidecarText("set_up_error_failed")
        }
    }

    private var codeLine: String {
        switch codeId {
        case SetUpName.codeOn:
            return sidecarText("recovery_code_active")
        case SetUpName.codeApproval:
            return sidecarText("recovery_code_waits")
        case SetUpName.codeUnknown:
            return sidecarText("recovery_code_active_unknown")
        case SetUpName.codeOff:
            return sidecarText("recovery_code_not_active")
        default:
            return hasOwnStore ? Self.onlyDeviceStore : sidecarText("only_device_hosted")
        }
    }

    private var olderCodeLine: String {
        codeId == SetUpName.codeOff ? sidecarText("recovery_code_old_stays") : sidecarText("recovery_code_old_until")
    }

    // a Mac keeps the app's folder, and the mail in it, when the app goes to
    // the Trash: only the computer's loss is named
    #if os(macOS)
    private static var ownStorePlan: String { sidecarText("set_up_free_plan_computer") }
    static var onlyDeviceStore: String { sidecarText("only_device_store_computer") }
    #else
    private static var ownStorePlan: String { sidecarText("set_up_free_plan") }
    static var onlyDeviceStore: String { sidecarText("only_device_store") }
    #endif
}
