//
//  TakeBackScreen.swift
//  URnetwork
//
//  The way back to a device that is kept here beside the one in place, as its
//  page draws it: what stays, then what brings the other one back, or why it
//  can't be now. Nothing is deleted for it, and nothing is put together (owner
//  decision 1245). The same as on Android (TakeBackScreen.kt); the sdk's
//  controller decides (sidecar_take_back_view_controller.go).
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
    /// since when the device in place is used here
    var startedAt: Date?
    /// what it has stored since then stays here too
    var staysSince = false
    /// a LostKeysCode id of what stands in the way, whatever opens the other
    /// one, "" for nothing
    var refusalId = ""
    /// what brings it back: the passphrase it had, whose field comes first, and
    /// the recovery code
    var hasPassField = false
    var hasCodeField = false
    /// neither: its keys were never lost, and the button alone does it
    var needsNothing = false
    var canTakeBack = false
    var retryAt: Date?
    /// a LostKeysCode id, "" for none
    var errorId = ""
    var wordPosition = 0
    var tryCount = 0

    /// There is no old device any more, or never was, and nothing to say of it.
    var isNothing: Bool { shown.body == .empty && errorId.isEmpty }
}

// MARK: what it says

extension TakeBackScreen {
    /// The device that a person left for an older one is the newer of the two,
    /// and no "old device" to them.
    var title: String { sidecarText(needsNothing ? "storage_use" : "take_back_title") }

    var button: String { sidecarText(staysSince ? "storage_use" : "take_back_title") }

    /// What it does, and what stays. `day` is this device's date and clock: what
    /// stays counts from there.
    func about(day: (Date) -> String) -> [String] {
        [
            needsNothing ? nil : sidecarText("take_back_opens"),
            staysSince ? sidecarText("take_back_stays", startedAt.map(day) ?? "") : nil,
        ].compactMap { $0 }
    }

    /// Why it can't be now, in the place of what would bring it back; nil where
    /// it can.
    var refusal: String? { words(refusalId) }

    /// Another look can find it gone: an admission stays.
    var canLookAgain: Bool { refusalId != LostKeysCode.takeBackAdmitted }

    /// Why the last try changed nothing, nil for none. It stands in the place
    /// of the page once the way is gone.
    var error: String? { words(errorId) }

    private func words(_ id: String) -> String? {
        switch id {
        case "":
            return nil
        case LostKeysCode.takeBackNothingKept, LostKeysCode.takeBackAdmitted:
            return sidecarText("take_back_admitted")
        case LostKeysCode.takeBackUnchecked:
            return sidecarText("take_back_unchecked")
        case LostKeysCode.takeBackMachines:
            return sidecarText("take_back_machines")
        case LostKeysCode.takeBackShared:
            return sidecarText("take_back_shared")
        case LostKeysCode.takeBackRevoked:
            return sidecarText("take_back_revoked")
        default:
            return LostKeysCode.words(id, wordPosition: wordPosition)
        }
    }

    private var isPassWrong: Bool { errorId == LostKeysCode.takeBackWrongPass }

    /// Under the passphrase's field, where it is what was wrong or there is no
    /// other field.
    func passError(time: (Date) -> String) -> String? {
        guard hasCodeField else { return lastError(time: time) }
        return isPassWrong ? error : nil
    }

    /// Over the button of one that asks for neither.
    func buttonError(time: (Date) -> String) -> String? { lastError(time: time) }

    /// Under the code's field: all but that the passphrase was wrong.
    func codeError(time: (Date) -> String) -> String? {
        retryAt == nil && isPassWrong ? nil : lastError(time: time)
    }

    private func lastError(time: (Date) -> String) -> String? {
        retryAt.map { sidecarText("recovery_code_too_many", time($0)) } ?? error
    }
}
