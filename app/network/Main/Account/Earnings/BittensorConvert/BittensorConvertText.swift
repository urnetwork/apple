//
//  BittensorConvertText.swift
//  URnetwork
//
//  The words for the ids the sdk's conversion names (BittensorConvertSnapshot
//  TitleId, BodyId, ErrorId and the others): the localizations repo's keys, each
//  at its English source, as the catalog looks them up. The sdk picks the id and
//  this file only spells it, with the snapshot's arguments. An id it does not
//  know shows nothing.
//

import Foundation
import URnetworkSdk

enum BittensorConvertText {

    /// The text of `id`; nil for "" and for an unknown id.
    static func text(_ id: String, convert: BittensorConvertInfo = BittensorConvertInfo()) -> String? {
        switch id {

        // the states
        case "bittensor_convert_title":
            return String(localized: "Convert SN25α to TAO")
        case "bittensor_convert_body":
            return String(localized: "The TAO lands on this same key. To send it, use a Bittensor wallet with your recovery phrase.")
        case "bittensor_key_no_longer_here":
            return String(localized: "This app no longer has the key")
        case "bittensor_key_deleted_body":
            return String(localized: "Claims keep working. To transfer or convert your SN25α, or to claim a Top 200 spot, use a Bittensor wallet holding your recovery phrase.")
        case "bittensor_convert_sending_title":
            return String(localized: "Sending your conversion")
        case "bittensor_convert_sending_body":
            return String(localized: "This usually takes a few seconds.")
        case "bittensor_convert_waiting_title":
            return String(localized: "Waiting for Bittensor")
        case "bittensor_convert_waiting_body":
            return String(localized: "Your conversion was sent. It usually takes about a minute. You can close the app and look again later.")
        case "bittensor_convert_done_title":
            return String(localized: "Converted")
        case "bittensor_convert_done_body":
            return String(localized: "\(convert.soldText) became \(convert.receivedText).")
        case "bittensor_convert_failed_title":
            return String(localized: "Nothing was converted")
        case "bittensor_convert_unknown_title":
            return String(localized: "Check your balance")
        case "bittensor_convert_unknown_body":
            return String(localized: "We couldn't confirm what this conversion did. Check your balance before you convert again.")

        // the form's notes
        case "bittensor_convert_fee_in_alpha":
            return String(localized: "This key has too little TAO for the fee, so it pays about \(convert.feeText) instead.")
        case "bittensor_convert_remainder":
            return String(localized: "The other \(convert.remainderText) converts too, because Bittensor doesn't keep a balance that small.")

        // why it can't convert, or didn't
        case "bittensor_convert_error_update":
            return String(localized: "Bittensor changed how converting works. The app needs an update before it can convert.")
        case "bittensor_convert_error_nothing":
            return String(localized: "There's no SN25α on this key yet.")
        case "bittensor_convert_error_too_little":
            return String(localized: "This key holds too little SN25α to convert. It has to cover the fee and Bittensor's smallest conversion.")
        case "bittensor_convert_error_amount_low":
            return String(localized: "The smallest conversion is about \(convert.errorText).")
        case "bittensor_convert_error_amount_high":
            return String(localized: "You can convert up to \(convert.errorText).")
        case "bittensor_convert_error_amount":
            return String(localized: "Enter an amount, like 1.5.")
        case "bittensor_convert_error_impact":
            return String(localized: "That much at once would move the price too far. Convert less at a time.")
        case "bittensor_convert_error_price":
            return String(localized: "The price moved, so nothing was sent. Check the new numbers and try again.")
        case "bittensor_convert_error_pending":
            return String(localized: "Another transaction from this key is still on its way. Try again in a few minutes.")
        case "bittensor_convert_error_refused":
            return String(localized: "Bittensor refused this conversion. Nothing was charged.")
        case "bittensor_convert_error_expired":
            return String(localized: "This conversion didn't go through in time, and now it can't. Nothing was charged.")
        case "bittensor_convert_error_failed":
            return String(localized: "Bittensor couldn't complete this conversion, so nothing was sold. The network fee was still charged.")
        case "bittensor_key_failure_keychain":
            return String(localized: "Couldn't read this device's secure storage. Unlock your device and try again.")
        case "bittensor_convert_error_chain":
            return String(localized: "Couldn't reach Bittensor. Try again in a minute.")

        // the buttons
        case "bittensor_convert_confirm":
            return String(localized: "Convert")
        case "try_again":
            return String(localized: "Try again")
        case "done":
            return String(localized: "Done")
        case "continue_txt":
            return String(localized: "Continue")

        default:
            return nil
        }
    }
}
