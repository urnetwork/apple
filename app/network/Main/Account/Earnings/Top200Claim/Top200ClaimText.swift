//
//  Top200ClaimText.swift
//  URnetwork
//
//  The words for the ids the sdk's claim names (SnFleetClaimSnapshot TitleId,
//  BodyId and the others): the localizations repo's keys, each at its English
//  source, as the catalog looks them up. The sdk picks the id, this file only
//  spells it, with the snapshot's arguments. An id it does not know shows
//  nothing.
//

import Foundation
import URnetworkSdk

enum Top200ClaimText {

    /// The text of `id`; nil for "" and for an unknown id.
    static func text(_ id: String, claim: Top200ClaimInfo = Top200ClaimInfo()) -> String? {
        switch id {

        // the states' titles and texts
        case "top200":
            return String(localized: "Top 200")
        case "earnings_top200_claiming_soon":
            return String(localized: "Claiming opens soon")
        case "earnings_top200_claiming_soon_body":
            return String(localized: "We'll let you know when you can claim your spot. A claimed fleet that ranks 201 or lower earns nothing.")
        case "top200_claim_owner_title":
            return String(localized: "Ask the network owner")
        case "top200_claim_owner_body":
            return String(localized: "Only the network owner can claim a spot. If that's you, sign in as the owner.")
        case "top200_claim_no_payout_title":
            return String(localized: "Set up payouts first")
        case "top200_claim_no_payout_body":
            return String(localized: "A spot needs a payout key, and your network doesn't have one yet.")
        case "top200_claim_not_yet_title":
            return String(localized: "Not ready to claim")
        case "top200_claim_not_yet_body":
            return String(localized: "You can claim while your network is measured and projected in the top 200. The leaderboard shows where it stands.")
        case "claim_your_spot":
            return String(localized: "Claim your spot")
        case "top200_claim_ready_body":
            return String(localized: "One tap claims a spot for your whole network. URnetwork picks the devices that add score. They leave the pool when the spot starts, and the rest stay in it. Open the app again a day or more later to finish.")
        case "top200_claim_ready_cost":
            return String(localized: "Registering costs a little TAO and isn't refunded. If your key has too little TAO, the app converts some of its SN25α, or URnetwork may cover the cost once. The app asks before it converts all your SN25α.")
        case "top200_claim_ready_cost_wallet":
            return String(localized: "Registering costs a little TAO and isn't refunded. You'll sign one message in your wallet, then run one btcli command on a computer.")
        case "leaderboard_protocol_claim_warning":
            return String(localized: "A claimed fleet that ranks 201 or lower earns nothing.")
        case "top200_claim_again_title":
            return String(localized: "You lost your spot")
        case "top200_claim_again_body":
            return String(localized: "Another miner's registration replaced yours. Claiming again pays the registration cost again, and it isn't refunded.")
        case "top200_claim_new_key_title":
            return String(localized: "Approve new payout key")
        case "top200_claim_new_key_body":
            return String(localized: "Your network's payout key changed. One tap lets the new key keep this spot going. Anything the spot earns still goes to the earlier key.")
        case "top200_claim_wallet_sign_title":
            return String(localized: "Approve in your wallet")
        case "top200_claim_wallet_sign_body":
            return String(localized: "Sign one message with the wallet that holds your payout key. It approves this device's key for the spot and moves no funds.")
        case "top200_claim_wallet_register_title":
            return String(localized: "Register from a computer")
        case "top200_claim_wallet_register_body":
            return String(localized: "Run this btcli command on the computer that holds your payout key. It costs about \(claim.amountText) TAO, which isn't refunded. The app goes on by itself once it's registered.")
        case "top200_claim_window_title":
            return String(localized: "Registering opens later")
        case "top200_claim_window_body":
            return String(localized: "Open the app after \(date(claim.dateMillis)) and it goes on by itself. Registering earlier could lose the spot before it starts. The registration cost isn't paid yet.")
        case "top200_claim_cost_title":
            return String(localized: "Waiting for lower cost")
        case "top200_claim_cost_body":
            return String(localized: "Registering costs more than usual right now. It usually drops within hours, and the app goes on by itself while it's open.")
        case "top200_claim_top_up_title":
            return String(localized: "Waiting for the TAO")
        case "top200_claim_top_up_body":
            return String(localized: "URnetwork is covering the registration cost. This can take up to an hour.")
        case "top200_claim_convert_all_title":
            return String(localized: "Convert all your SN25α?")
        case "top200_claim_convert_all_body":
            return String(localized: "Registering needs TAO, and your SN25α balance is too small to convert only part of it. The app would convert all \(claim.soldText) into about \(claim.receivedText). Registering uses part of that, and the rest stays on your key. Or send about \(claim.amountText) TAO to the address below, then open this screen again.")
        case "top200_claim_needs_device_title":
            return String(localized: "No device ready yet")
        case "top200_claim_needs_device_update":
            return String(localized: "None of your devices can join the spot yet. Update URnetwork on a device that provides, and keep it online. The registration cost isn't paid until one is ready.")
        case "top200_claim_needs_device_online":
            return String(localized: "None of your devices can join the spot yet. Turn on providing on a device with the latest URnetwork, and keep it online. The registration cost isn't paid until one is ready.")
        case "top200_claim_needs_device_stopped":
            return String(localized: "Your payout key or spot key changed, so your devices stopped signing. If you changed it, let each device join again, in the app on that device. The registration cost isn't paid until one is ready.")
        case "top200_claim_converting_title":
            return String(localized: "Converting SN25α to TAO")
        case "top200_claim_converting_body":
            return String(localized: "This pays the registration cost. Any TAO left over stays on your key.")
        case "top200_claim_funds_title":
            return String(localized: "Not enough TAO")
        case "top200_claim_funds_body":
            return String(localized: "Your payout key needs about \(claim.amountText) TAO more to register. Send it to the address below, then try again.")
        case "top200_claim_registering_title":
            return String(localized: "Registering your spot")
        case "top200_claim_registering_body":
            return String(localized: "Bittensor is confirming it. This usually takes about a minute.")
        case "top200_claim_choosing_title":
            return String(localized: "Choosing your devices")
        case "top200_claim_choosing_body":
            return String(localized: "This takes about 12 hours after you claim. Your devices check in, then URnetwork picks one for each IP prefix. Open the app again after that to finish.")
        case "top200_claim_publishing_title":
            return String(localized: "Publishing your devices")
        case "top200_claim_publishing_body":
            return String(localized: "The list of picked devices is being recorded on Bittensor. This goes on by itself.")
        case "top200_claim_devices_title":
            return String(localized: "Your devices are signing")
        case "top200_claim_devices_body":
            return String(localized: "Signed: \(claim.ready) of \(claim.chosen). Each device signs by itself while it's online.")
        case "top200_claim_done_title":
            return String(localized: "Your spot is claimed")
        case "top200_claim_done_body":
            return String(localized: "\(claim.bound) devices are in it.")
        case "top200_claim_done_renew":
            return String(localized: "It renews by itself if you open the app on this device at least once a week.")
        case "top200_claim_elsewhere_title":
            return String(localized: "Claimed on another device")
        case "top200_claim_elsewhere_body":
            return String(localized: "The key for this spot is on another device in your network. Open the app there at least once a week to keep the spot renewed.")

        // a claim that stopped, and why
        case "top200_claim_failed_title":
            return String(localized: "Something went wrong")
        case "bittensor_key_failure_keychain":
            return String(localized: "Couldn't read this device's secure storage. Unlock your device and try again.")
        case "top200_claim_error_no_store":
            return String(localized: "This device has no secure storage for the spot's key. Claim on another device in your network.")
        case "top200_claim_error_server":
            return String(localized: "Couldn't finish this step with URnetwork. The app tries again by itself.")
        case "top200_claim_error_chain":
            return String(localized: "Couldn't finish this step on Bittensor. The app tries again by itself.")
        case "top200_claim_error_refused":
            return String(localized: "URnetwork didn't accept this key's approval. Try again.")
        case "bittensor_error_message_mismatch":
            return String(localized: "The wallet signed a different request. Start again.")
        case "top200_claim_error_list":
            return String(localized: "The device list didn't pass this device's checks, so nothing was signed. The app tries again by itself.")
        case "top200_claim_error_top_up":
            return String(localized: "URnetwork can't cover the registration cost right now. Try again later.")
        case "top200_claim_error_closed":
            return String(localized: "Bittensor isn't taking registrations right now, so the registration cost wasn't paid. Try again later.")
        case "top200_claim_error_old_key":
            return String(localized: "This spot belongs to your earlier payout key, so the new one can't register it. The registration cost wasn't paid.")

        // under any state
        case "top200_claim_still_to_update":
            return String(localized: "\(claim.stillToUpdate) devices can't be picked yet. They may need an update.")

        // the buttons
        case "bittensor_key_set_up":
            return String(localized: "Set up payouts")
        case "earnings_top200_see_board":
            return String(localized: "See the Protocol leaderboard")
        case "continue_txt":
            return String(localized: "Continue")
        case "top200_claim_convert_all_confirm":
            return String(localized: "Convert all and claim")
        case "bittensor_choose_wallet":
            return String(localized: "Choose your Bittensor wallet")
        case "bittensor_manual_copy_command":
            return String(localized: "Copy btcli command")
        case "try_again":
            return String(localized: "Try again")

        // this device's row, and its dialog
        case "top200_claim_device_joining":
            return String(localized: "This device joins the spot on \(date(claim.deviceDateMillis)). Until then it stays in the pool.")
        case "top200_claim_device_in":
            return String(localized: "This device is in the spot, so it isn't in the pool.")
        case "top200_claim_device_left":
            return String(localized: "This device left the spot. It's back in the pool from \(date(claim.deviceDateMillis)).")
        case "top200_claim_device_left_now":
            return String(localized: "This device left the spot. It's in the pool.")
        case "top200_claim_device_stopped":
            return String(localized: "Your network's payout key or spot key changed, so this device stopped signing. If you changed it, let it join again.")
        case "top200_claim_leave_failed":
            return String(localized: "Couldn't take this device out yet. It won't sign anything new. Try again.")
        case "top200_claim_leave":
            return String(localized: "Take this device out")
        case "top200_claim_rejoin":
            return String(localized: "Let it join again")
        case "top200_claim_leave_title":
            return String(localized: "Take this device out?")
        case "top200_claim_leave_body":
            return String(localized: "When the next epoch starts, on \(date(claim.deviceDateMillis)), it's out of the spot and in the pool. Your other devices stay in the spot.")
        case "top200_claim_leave_confirm":
            return String(localized: "Take it out")

        // the notification, and the claimed tile's link
        case "top200_claim_reminder_title":
            return String(localized: "Continue your Top 200 claim")
        case "top200_claim_reminder_body":
            return String(localized: "Open URnetwork on this device for the next step.")
        case "top200_claim_open":
            return String(localized: "See your spot")

        default:
            return nil
        }
    }

    /// A moment as the reader's local date and time.
    private static func date(_ millis: Int64) -> String {
        SnPayoutLine.formatTime(millis)
    }
}
