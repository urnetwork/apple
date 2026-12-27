//
//  WaitingScreen.swift
//  URnetwork
//
//  A device that is set up and isn't in its network yet, as its page draws it:
//  who lets it in, the number they compare, and the person's own way in by
//  their recovery code. The same as on Android (WaitingScreen.kt); the sdk's
//  controller decides (sidecar_waiting_view_controller.go).
//

import Foundation

/// The sdk's ids (SdkSidecarWaiting…), which test-sidecar-foundation_test.go
/// holds to the sdk's own. Who lets a device in is SidecarEntryName's.
enum WaitingName {
    static let reading = "reading"
    /// no device started the network: the set-up page does
    static let noFirstDevice = "no_first_device"
    static let toBeLetIn = "waiting"
    static let letIn = "let_in"
    static let removed = "removed"

    // where the recovery code stands
    static let codeTrying = "trying"
    static let codeSent = "sent"
    static let codeCounts = "counts"
    static let codeCountsByHolder = "counts_by_holder"
    static let codeAdmin = "admin"
    /// it isn't enough by itself, or no longer: an admin or another Owner signs
    static let codeSignature = "signature"
    static let codeAgain = "again"
    static let codeStopped = "stopped"
    static let codeEnded = "ended"
    static let codeRemoved = "removed"
    static let codeExpired = "expired"
    static let codeOtherNetwork = "other_network"

    // why an entered code changed nothing
    static let errorWords = "words"
    static let errorChecksum = "checksum"
    static let errorNotActive = "not_active"
    static let errorOtherCode = "other_code"
    static let errorRefused = "refused"
    static let errorOffline = "offline"
    static let errorFailed = "failed"
    static let errorUnread = "unread"
}

struct WaitingScreen {
    var version: Int64 = 0
    /// a WaitingName state
    var stateId = WaitingName.reading
    /// who lets it in, a SidecarEntryName, "" while that isn't known
    var byId = ""
    /// a WaitingName code, "" while none was entered
    var codeId = ""
    /// a WaitingName error, "" for none
    var errorId = ""
    /// the place of the first word that isn't on the list, 0 for none
    var wordPosition = 0
    var isOffline = false
    /// three lines, "" while there is none to compare
    var safetyNumber = ""
    /// what lets it in on a computer with ur
    var urCommand = ""
    var canEnterCode = false
    /// the network can be asked once more, and is being asked
    var canLookAgain = false
    var isLooking = false
    /// how long after its entry the code counts, 0 for at once
    var codeWaitHours = 0
    var codeNeedsAdmin = false
    var codeAt: Date?
    /// in the last whole day on which the code can still count
    var codeUntil: Date?
    /// grows when an entry was used up
    var codesUsed = 0
    /// this device started new after it lost its keys, and the old one can
    /// still come back
    var hasOldDevice = false
    /// the key it was given lets no devices in any more, so somebody has to
    var isKeyRefused = false

    /// There is something to say of it: before that the host's own state says
    /// why, or an outline stands here.
    var isKnown: Bool { stateId == WaitingName.toBeLetIn || stateId == WaitingName.letIn }

    var isTrying: Bool { codeId == WaitingName.codeTrying }

    /// The code is what this page is for now, so its field is open without a
    /// press.
    var asksForCode: Bool {
        guard canEnterCode else { return false }
        return byId == SidecarEntryName.byCode
            || [WaitingName.codeAgain, WaitingName.codeEnded, WaitingName.codeExpired].contains(codeId)
    }

    /// `isOpened` once the person pressed "Use your recovery code".
    func showsField(isOpened: Bool) -> Bool {
        isTrying || canEnterCode && (isOpened || asksForCode)
    }
}

// MARK: what it says

extension WaitingScreen {
    /// Who lets this device in, or that it is in. Nil where the lines about the
    /// code say it, and while it isn't known.
    var line: String? {
        if stateId == WaitingName.letIn {
            // a recovery can need the code once more, which the code's line asks
            return codeId == WaitingName.codeAgain ? nil : sidecarText("waiting_let_in")
        }
        switch byId {
        case SidecarEntryName.byNobody:
            return sidecarText("waiting_nobody")
        case SidecarEntryName.byAdmin:
            return sidecarText("waiting_line_admin")
        case SidecarEntryName.byDevice:
            return sidecarText("waiting_line_device")
        default:
            return nil
        }
    }

    /// Somebody else compares the number, so the page shows it, or says when.
    var hasNumber: Bool {
        stateId == WaitingName.toBeLetIn && byId != SidecarEntryName.byNobody && byId != SidecarEntryName.byCode
    }

    /// Over the number: where it is compared. `settings` is Settings' own name.
    func numberNote(settings: String) -> String {
        if safetyNumber.isEmpty {
            return sidecarText("waiting_no_number")
        }
        switch byId {
        case SidecarEntryName.byAdmin:
            return sidecarText("waiting_ask_admin")
        case SidecarEntryName.byDevice:
            return sidecarText("waiting_where", settings, sidecarText("other_device_title"))
        default:
            // not known yet: the number alone
            return sidecarText("team_wait_number")
        }
    }

    /// Where a code that was entered stands, nil for none. `sending` is the
    /// app's own word for that, `at` and `until` the times on this device's
    /// clock: three days ahead, so never the time alone.
    func codeLine(sending: String, at: String, until: String) -> String? {
        switch codeId {
        case "", WaitingName.codeTrying:
            return nil
        case WaitingName.codeSent:
            return sending
        case WaitingName.codeCounts:
            return sidecarText("waiting_code_counts", at)
        case WaitingName.codeCountsByHolder:
            return sidecarText("waiting_code_counts_holder", at, until)
        case WaitingName.codeAdmin:
            return sidecarText("waiting_code_admin")
        case WaitingName.codeSignature:
            // no time: it counts from one only once somebody signed
            return sidecarText("waiting_code_signature")
        case WaitingName.codeAgain:
            return sidecarText("waiting_code_again")
        case WaitingName.codeStopped:
            return sidecarText("waiting_code_stopped")
        case WaitingName.codeRemoved:
            return sidecarText("waiting_code_removed")
        case WaitingName.codeExpired:
            return sidecarText("waiting_code_unanswered")
        case WaitingName.codeOtherNetwork:
            return sidecarText("waiting_code_other_network")
        default:
            return sidecarText("waiting_code_ended")
        }
    }

    /// Before the code is entered: what it does, and when.
    var codeNotes: [String] {
        guard stateId == WaitingName.toBeLetIn else { return [] }
        return [
            codeWaitHours == 0 ? sidecarText("waiting_code_now") : sidecarText("waiting_code_after", codeWaitHours)
        ] + (codeNeedsAdmin ? [sidecarText("waiting_line_admin")] : [])
    }

    /// Why the last entry changed nothing, nil for none.
    var codeError: String? {
        switch errorId {
        case "", WaitingName.errorUnread:
            // the second is said at the button it is of
            return nil
        case WaitingName.errorWords:
            return 0 < wordPosition
                ? sidecarText("recovery_code_word", wordPosition)
                : sidecarText("recovery_code_length")
        case WaitingName.errorChecksum:
            return sidecarText("recovery_code_checksum")
        case WaitingName.errorNotActive:
            return sidecarText("recovery_code_not_yours")
        case WaitingName.errorOtherCode:
            return sidecarText("waiting_code_other")
        case WaitingName.errorRefused:
            return sidecarText("waiting_code_refused")
        default:
            return sidecarText("set_up_error_failed")
        }
    }
}
