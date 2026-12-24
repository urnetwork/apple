//
//  LostKeysScreen.swift
//  URnetwork
//
//  A device that lost its keys, as its page draws it: the recovery code that
//  opens what it kept, or starting new and who then lets it in. The same as on
//  Android (LostKeysScreen.kt); the sdk's controller decides
//  (sidecar_lost_keys_view_controller.go).
//

import Foundation

/// The sdk's ids (SdkSidecarLostKeys…), which test-sidecar-foundation_test.go
/// holds to the sdk's own.
enum LostKeysName {
    static let choose = "choose"
    static let opening = "opening"
    /// what was kept here is open again
    static let opened = "opened"
    static let starting = "starting"
    /// this device started new
    static let started = "started"

    // who lets it in once it started new
    static let admitterNobody = "nobody"
    /// a store on this device alone, which it begins again
    static let admitterItself = "itself"
    static let admitterDevice = "device"
    static let admitterAdmin = "admin"
    static let admitterCode = "code"
    static let admitterNoCodePage = "no_code_page"
    static let admitterUnknown = "unknown"
}

/// Why a press changed nothing, the sdk's SdkSidecarCode…, held to it in the
/// same way.
enum LostKeysCode {
    static let recoveryWords = "RECOVERY_CODE_WORDS"
    static let recoveryChecksum = "RECOVERY_CODE_CHECKSUM"
    static let recoveryUnlockWrongCode = "RECOVERY_UNLOCK_WRONG_CODE"
    static let lostKeysWrongPass = "LOST_KEYS_WRONG_PASS"
    static let startOverChanged = "START_OVER_CHANGED"
    static let startOverRevoked = "START_OVER_REVOKED"
    static let takeBackNothingKept = "TAKE_BACK_NOTHING_KEPT"
    static let takeBackAdmitted = "TAKE_BACK_ADMITTED"
    static let takeBackUnchecked = "TAKE_BACK_UNCHECKED"
    static let takeBackMachines = "TAKE_BACK_MACHINES"
    static let takeBackShared = "TAKE_BACK_SHARED"
    static let takeBackRevoked = "TAKE_BACK_REVOKED"
    static let takeBackWrongPass = "TAKE_BACK_WRONG_PASS"

    /// SdkSidecarErrorOtherMember: the keys are another member's
    static let otherMember = "other_member"

    /// Why what was typed opened nothing.
    static func words(_ id: String, wordPosition: Int) -> String {
        switch id {
        case recoveryWords:
            return 0 < wordPosition
                ? sidecarText("recovery_code_word", wordPosition)
                : sidecarText("recovery_code_length")
        case recoveryChecksum:
            return sidecarText("recovery_code_checksum")
        case recoveryUnlockWrongCode:
            return sidecarText("recovery_code_wrong")
        case lostKeysWrongPass, takeBackWrongPass:
            return sidecarText("take_back_wrong_pass")
        case otherMember:
            return sidecarText("sidecar_state_other_sign_in")
        default:
            return sidecarText("lost_keys_open_failed")
        }
    }
}

struct LostKeysScreen {
    var version: Int64 = 0
    /// of what is lost here: empty once nothing is
    var shown = KitShown.loading
    /// a LostKeysName step
    var stateId = LostKeysName.choose
    /// the passphrase opens it, which only a computer's keys can have had
    var hasPassField = false
    var hasCodeField = false
    /// a try is allowed now, with either
    var canUnlock = false
    /// starting new can be taken back until the network lets the new device in
    var canComeBack = false
    /// LostKeysCode ids, "" for none
    var passErrorId = ""
    var codeErrorId = ""
    /// the place of the first word that isn't on the list, 0 for none
    var wordPosition = 0
    /// when the next try is taken, nil for now
    var retryAt: Date?
    /// a LostKeysName admitter, "" while that isn't known
    var admitterId = ""
    var isOffline = false
    var canStartNew = false
    /// the recovery code lets the new device in by itself, and only days later
    var codeAdmits = false
    var codeWaits = false
    /// others let it in only together with the recovery code
    var codeNeeded = false
    /// a LostKeysCode id, "" for none
    var startErrorId = ""
    /// grows with each try that went out: what was typed goes
    var tryCount = 0

    /// It worked, or the keys came back: the page it was opened from goes on.
    var isOver: Bool {
        stateId == LostKeysName.opened || stateId == LostKeysName.started || shown.body == .empty
    }

    /// Not where nobody could let the new device in.
    var offersStart: Bool { admitterId != LostKeysName.admitterNobody }
}

// MARK: what it says

extension LostKeysScreen {
    /// Who lets this device in once it started new. Nil while that isn't known,
    /// and for a store that is this device's own.
    var admitterLine: String? {
        let who: String
        switch admitterId {
        case LostKeysName.admitterNobody:
            who = "lost_keys_admit_nobody"
        case LostKeysName.admitterDevice:
            who = "lost_keys_admit_device"
        case LostKeysName.admitterAdmin:
            who = codeNeeded ? "lost_keys_admit_admin_and_code" : "lost_keys_admit_admin"
        case LostKeysName.admitterCode:
            who = codeWaits ? "lost_keys_admit_code_later" : "lost_keys_admit_code"
        case LostKeysName.admitterUnknown:
            who = "lost_keys_admit_unknown"
        default:
            return nil
        }
        guard codeAdmits, admitterId != LostKeysName.admitterCode else { return sidecarText(who) }
        return [who, codeWaits ? "lost_keys_admit_or_code_later" : "lost_keys_admit_or_code"]
            .map { sidecarText($0) }
            .joined(separator: " ")
    }

    /// What starting new costs, what stays here of either device, and who lets
    /// this one in then: the question before it.
    var question: String {
        let cost: String
        if !canComeBack {
            cost = "lost_keys_start_body"
        } else {
            cost = hasPassField ? "lost_keys_start_back_pass" : "lost_keys_start_back"
        }
        return [sidecarText(cost), canComeBack ? sidecarText("lost_keys_start_kept") : nil, admitterLine]
            .compactMap { $0 }.joined(separator: "\n\n")
    }

    var passError: String? {
        passErrorId.isEmpty ? nil : LostKeysCode.words(passErrorId, wordPosition: 0)
    }

    /// Why the last words did nothing, or when the next ones are taken. `time`
    /// is this device's clock.
    func codeError(time: (Date) -> String) -> String? {
        if let retryAt {
            return sidecarText("recovery_code_too_many", time(retryAt))
        }
        return codeErrorId.isEmpty ? nil : LostKeysCode.words(codeErrorId, wordPosition: wordPosition)
    }

    /// Why starting new changed nothing. The page's own line says that there is
    /// no connection.
    var startError: String? {
        guard !startErrorId.isEmpty, !isOffline else { return nil }
        switch startErrorId {
        case LostKeysCode.startOverChanged:
            return sidecarText("lost_keys_start_changed")
        case LostKeysCode.startOverRevoked:
            return sidecarText("sidecar_state_revoked")
        case LostKeysCode.otherMember:
            return sidecarText("sidecar_state_other_sign_in")
        default:
            return sidecarText("lost_keys_start_failed")
        }
    }
}
