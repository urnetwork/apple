//
//  UpdateReferralNetworkSheetViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 6/12/25.
//

import Foundation
import URnetworkSdk
import SwiftUI

extension UpdateReferralNetworkSheet {

    /**
     * The sheet's field and its line. Linking and unlinking are the sdk's
     * (ReferralCodeViewController, through ReferralLinkViewModel): it
     * normalizes the code, refuses one that is not complete or a second change
     * while one is out, and answers with an outcome kind, which this words.
     */
    @MainActor
    class ViewModel: ObservableObject {

        @Published var referralCode: String = ""

        @Published var codeInputSupportingText: LocalizedStringKey = ""

        @Published var unlinkAlertVisible: Bool = false

        /// Links the referral network of the typed code; `onLinked` runs once
        /// it is linked. Any other outcome is said under the field.
        func updateReferralNetwork(_ referral: ReferralLinkViewModel, onLinked: @escaping @MainActor () -> Void) {
            codeInputSupportingText = ""
            referral.updateReferralNetwork(code: referralCode) { [weak self] outcome in
                if outcome == SdkReferralNetworkUpdateOutcomeLinked {
                    onLinked()
                } else {
                    self?.codeInputSupportingText = ViewModel.outcomeText(outcome)
                }
            }
        }

        /// Unlinks the referral network; `onUnlinked` runs once it is
        /// unlinked. A failure is said under the field.
        func unlinkReferralNetwork(_ referral: ReferralLinkViewModel, onUnlinked: @escaping @MainActor () -> Void) {
            codeInputSupportingText = ""
            referral.unlinkReferralNetwork { [weak self] outcome in
                if outcome == SdkReferralNetworkUpdateOutcomeUnlinked {
                    onUnlinked()
                } else {
                    self?.codeInputSupportingText = ViewModel.outcomeText(outcome)
                }
            }
        }

        /// The line for an outcome that did not link or unlink
        /// (SdkReferralNetworkUpdateOutcome*). A request that failed is never
        /// worded as an invalid code.
        private static func outcomeText(_ outcome: String) -> LocalizedStringKey {
            switch outcome {
            case SdkReferralNetworkUpdateOutcomeInvalid:
                return "Invalid referral code. Please try again."
            case SdkReferralNetworkUpdateOutcomeCapped:
                return "This code has been used up"
            default:
                return "Something went wrong. Please try again later."
            }
        }
    }

}
