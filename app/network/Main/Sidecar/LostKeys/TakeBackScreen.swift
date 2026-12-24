//
//  TakeBackScreen.swift
//  URnetwork
//
//  The way back from having started new, as its page draws it: what goes
//  first, then what brings the old device back. Where this device started a
//  storage of its own and that holds anything, there is no way back (owner
//  decision 1245). The same as on Android
//  (TakeBackScreen.kt); the sdk's controller decides
//  (sidecar_take_back_view_controller.go).
//

import Foundation

/// The sdk's ids (SdkSidecarTakeBack…), held to it as LostKeysName's are.
enum TakeBackName {
    static let choose = "choose"
    static let returning = "returning"
    /// the old device is back
    static let returned = "returned"
}

struct TakeBackScreen {
    var version: Int64 = 0
    /// of what is kept here: empty where nothing can come back
    var shown = KitShown.loading
    /// a TakeBackName
    var stateId = TakeBackName.choose
    /// when this device started new
    var startedAt: Date?
    /// its storage holds something since then, which going back would delete
    var isStored = false
    /// whether it does couldn't be read
    var isUnread = false
    /// the storage is elsewhere, and what this device kept for itself goes
    var losesSince = false
    /// what brings it back: the passphrase it had, whose field comes first, and
    /// the recovery code
    var hasPassField = false
    var hasCodeField = false
    var canTakeBack = false
    var retryAt: Date?
    /// a LostKeysCode id, "" for none
    var errorId = ""
    var wordPosition = 0
    var tryCount = 0

    /// What shows, of the read and of what the storage holds.
    var page: KitShown {
        isUnread && shown.body == .content ? KitShown(body: .failed, canRetry: true) : shown
    }

    /// There is no old device any more, or never was, and nothing to say of it.
    var isNothing: Bool { shown.body == .empty && errorId.isEmpty }
}

// MARK: what it says

extension TakeBackScreen {
    /// What it would take, or why it can't be done; nil where nothing goes.
    /// `day` is this device's date and clock: it counts from there.
    func loses(day: (Date) -> String) -> String? {
        guard isStored || losesSince else { return nil }
        return sidecarText(isStored ? "take_back_stored" : "take_back_loses", startedAt.map(day) ?? "")
    }

    /// Why the last try changed nothing, nil for none. It stands in the place
    /// of the page once the way is gone.
    var error: String? {
        switch errorId {
        case "":
            return nil
        case LostKeysCode.takeBackNothingKept, LostKeysCode.takeBackAdmitted:
            return sidecarText("take_back_admitted")
        case LostKeysCode.takeBackUnchecked:
            return sidecarText("take_back_unchecked")
        case LostKeysCode.takeBackMachines:
            return sidecarText("take_back_machines")
        case LostKeysCode.takeBackRevoked:
            return sidecarText("take_back_revoked")
        default:
            return LostKeysCode.words(errorId, wordPosition: wordPosition)
        }
    }

    private var isPassWrong: Bool { errorId == LostKeysCode.takeBackWrongPass }

    /// Under the passphrase's field, where it is what was wrong or there is no
    /// other field.
    func passError(time: (Date) -> String) -> String? {
        guard hasCodeField else { return lastError(time: time) }
        return isPassWrong ? error : nil
    }

    /// Under the code's field: all but that the passphrase was wrong.
    func codeError(time: (Date) -> String) -> String? {
        retryAt == nil && isPassWrong ? nil : lastError(time: time)
    }

    private func lastError(time: (Date) -> String) -> String? {
        retryAt.map { sidecarText("recovery_code_too_many", time($0)) } ?? error
    }
}
