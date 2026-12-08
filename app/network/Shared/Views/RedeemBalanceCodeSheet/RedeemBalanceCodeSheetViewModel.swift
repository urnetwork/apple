//
//  RedeemBalanceCodeSheetViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 1/9/26.
//

import Foundation
import URnetworkSdk

/**
 * A credited redeem, from the server's answer: the data the code added to the
 * network's balance (transfer_balance.balance_byte_count) and, for a Pro gift
 * code, the year of Pro it granted (pro).
 *
 * A data code is data only: the server grants its transfer balance with
 * pro = false (RedeemBalanceCodeInTx) and the answer has no pro, so it is
 * confirmed as data added. A gift code grants a year of Pro
 * (mmm/GIFTOFPRIVACY.md §5, §10.2), starting now or, when queued, after the
 * network's current paid Pro period; its answer still carries a transfer
 * balance, of 0 bytes. BalanceCodeRedeemedView confirms either. The server
 * grants in the redeem itself, so the balance and the plan are read once
 * after it, never through the purchase confirmation poll, which waits for a
 * store's webhook.
 */
struct RedeemedBalanceCode: Equatable {

    /// The year of Pro a gift code granted.
    struct ProGrant: Equatable {
        let startTime: Date?
        let endTime: Date?
        /// The year starts after the network's current paid Pro period; false
        /// when that is not known (a code read back from the redeemed list).
        let queued: Bool
    }

    let addedByteCount: Int64
    /// nil for a data code
    let pro: ProGrant?

    init(addedByteCount: Int64, pro: ProGrant? = nil) {
        self.addedByteCount = addedByteCount
        self.pro = pro
    }

    /// A redeemed classification (the sdk's RedeemBalanceCodeAndClassify):
    /// the data a data code added, or a gift code's year of Pro. A gift this
    /// network already held, found on its redeemed list after a lost answer,
    /// has only the end of its year, so it confirms as "A year of Pro is
    /// yours.", true either way.
    init(classification: SdkBalanceCodeRedeemClassification) {
        self.addedByteCount = classification.addedByteCount
        self.pro = classification.pro.map { pro in
            ProGrant(
                startTime: Self.date(pro.startTime),
                endTime: Self.date(pro.endTime),
                queued: pro.queued
            )
        }
    }

    private static func date(_ time: SdkTime?) -> Date? {
        time.map { Date(timeIntervalSince1970: TimeInterval($0.unixMilli()) / 1000) }
    }
}


extension RedeemBalanceCodeSheet {
    
    enum RedeemBalanceCodeError: Error {
        case inProgress
        /// The server refused the code (the sdk's invalid outcome), in the
        /// server's words when it sent any.
        case unknown(String)
        /// The code was not redeemed now and is not invalid, in this app's
        /// words (ViewModel.notRedeemedMessage): a good code the server will
        /// not redeem here, a code already redeemed, or no answer.
        case refused(String)
    }
    
    /**
     * The redeem sheet's state. What a redeem did is the sdk's
     * (Api.RedeemBalanceCodeAndClassify, owner 2026-12-08: "Fix now, through
     * the SDK"): it sends the code as typed, reads the network's redeemed-code
     * list itself when the redeem did not credit, and classifies. The sheet
     * draws each outcome:
     *   - redeemed: the confirmation (a gift found on the list confirms as
     *     its year of Pro);
     *   - invalid: "Invalid balance code" under the field;
     *   - already redeemed, redeemed by another account, no answer, and a
     *     discounted gift pack's year on this account: why, in this app's
     *     words, never "invalid", since the data may be on the balance
     *     already, another account used the code, or the code is good for
     *     someone else.
     */
    @MainActor
    class ViewModel: ObservableObject {
        
        @Published var code: String = ""
        @Published var redeemState: ValidationState = .notChecked
        /// Why the code was not redeemed now when it is not invalid: a year
        /// from a discounted gift pack on the account that bought the pack or
        /// on one that got the welcome offer (owner 2026-11-30, "No
        /// self-redeem of discounted gifts"), a code this network already
        /// redeemed (whose data is then on the balance), a code another
        /// network redeemed (a gift someone else used), or a redeem that got no
        /// answer and may have committed. Cleared by the next redeem.
        @Published private(set) var notRedeemedMessage: String?
        
        let domain = "[RedeemBalanceCodeSheetViewModel]"
        
        let api: UrApiServiceProtocol
        
        init(api: UrApiServiceProtocol) {
            self.api = api
        }

        /// Redeem is offered for a code of a code's length as the server reads
        /// a typed code (the sdk's IsBalanceCodeFormatValid), so a code typed
        /// as the card prints it, in groups of four, can be sent. It is sent
        /// as typed.
        var canRedeem: Bool {
            redeemState != .validating && SdkIsBalanceCodeFormatValid(code)
        }

        func redeem() async -> Result<RedeemedBalanceCode, Error> {
  
            if self.redeemState == .validating {
                return .failure(RedeemBalanceCodeError.inProgress)
            }
            
            self.redeemState = .validating
            if self.notRedeemedMessage != nil {
                self.notRedeemedMessage = nil
            }

            let code = self.code

            let classification: SdkBalanceCodeRedeemClassification
            do {
                classification = try await api.redeemBalanceCodeAndClassify(code)
            } catch(let error) {
                // no api to redeem with: nothing was sent
                print("\(domain) Error redeeming balance code: \(error)")
                let unknown = SdkBalanceCodeRedeemClassification()
                unknown.outcome = SdkBalanceCodeRedeemOutcomeUnknown
                classification = unknown
            }

            switch classification.outcome {
            case SdkBalanceCodeRedeemOutcomeRedeemed:
                self.redeemState = .valid
                return .success(RedeemedBalanceCode(classification: classification))
            case SdkBalanceCodeRedeemOutcomeInvalid:
                self.redeemState = .invalid
                let message = classification.refusalMessage
                return .failure(RedeemBalanceCodeError.unknown(message.isEmpty ? "An unknown error occurred redeeming the balance code" : message))
            default:
                let message = Self.notRedeemedMessage(outcome: classification.outcome)
                self.notRedeemedMessage = message
                self.redeemState = .notChecked
                return .failure(RedeemBalanceCodeError.refused(message))
            }

        }

        /// This app's words for a code that was not redeemed now and is not
        /// invalid (the sdk's BalanceCodeRedeemOutcome*).
        nonisolated static func notRedeemedMessage(outcome: String) -> String {
            switch outcome {
            case SdkBalanceCodeRedeemOutcomeOwnGift:
                return String(localized: "This gift can't be redeemed by the account that bought it. Share it with someone else.")
            case SdkBalanceCodeRedeemOutcomeWelcomeOffer:
                return String(localized: "This discounted gift can't be redeemed by an account that already got the welcome offer. Share it with someone else.")
            case SdkBalanceCodeRedeemOutcomeAlreadyRedeemed:
                return String(localized: "This balance code has already been redeemed. If you redeemed it earlier, the data is already on your balance.")
            case SdkBalanceCodeRedeemOutcomeRedeemedElsewhere:
                // another network redeemed it: never the data line above
                return String(localized: "This code has already been redeemed by another account.")
            default:
                // no answer: the redeem may have committed
                return String(localized: "We couldn't reach the server — check your connection. If you were charged, the code may already be applied; check your balance before trying again.")
            }
        }
        
    }
    
}
