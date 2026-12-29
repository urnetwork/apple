//
//  CreateNetworkInstantViewModel.swift
//  URnetwork
//

import Foundation
import SwiftUI
import URnetworkSdk

extension CreateNetworkInstantView {

    @MainActor
    class ViewModel: ObservableObject {

        private let urApiService: UrApiServiceProtocol

        /// The sign-up form's "Periodic product updates" switch, on by default.
        @Published var productUpdates: Bool = true

        @Published var termsAgreed: Bool = false {
            didSet {
                errorMessage = nil
                validateForm()
            }
        }

        @Published private(set) var isCreatingAccount: Bool = false

        @Published private(set) var formIsValid: Bool = false

        @Published private(set) var errorMessage: String?

        /**
         * The optional referral code, always visible above Create Account.
         * Instant accounts can be referred too -- the server links the
         * referral on any create path.
         */
        let referralEntry: ReferralCodeEntry

        let domain = "CreateNetworkInstantViewModel"

        init(urApiService: UrApiServiceProtocol) {
            self.urApiService = urApiService
            self.referralEntry = ReferralCodeEntry(entry: urApiService.newReferralCodeEntry())
        }

        func setErrorMessage(_ message: String?) {
            errorMessage = message
        }

        private func validateForm() {
            formIsValid = termsAgreed && !isCreatingAccount
        }

        func createInstantAccount(request: NetworkLoginRequest? = nil) async -> (jwt: String, seedphrase: String)? {

            if let request, !request.isCurrent { return nil }
            if isCreatingAccount {
                return nil
            }

            guard termsAgreed else {
                errorMessage = "You must agree to the Terms and Privacy Policy"
                return nil
            }

            isCreatingAccount = true
            errorMessage = nil

            defer {
                if request?.isCurrent != false { isCreatingAccount = false }
            }

            do {
                let result = try await urApiService.createInstantAccount(
                    referralCode: referralEntry.createCode,
                    productUpdatesOptOut: !productUpdates
                )
                guard request?.isCurrent != false else { return nil }
                return result
            } catch {
                guard request?.isCurrent != false else { return nil }
                // the account's cap of active sessions says how to free one,
                // and a refusal says why in the server's words
                // (signInFailureText, the sdk's SignInErrorText)
                if ApiFailure.of(error)?.outcomeUnknown == true {
                    // the next try is answered as the first one, with its
                    // recovery phrase (the sdk's api_sign_up_resume.go)
                    errorMessage = String(localized: "We couldn't confirm your account was created. Try again now without changing anything: if it was created, its recovery phrase will be shown.")
                } else {
                    errorMessage = signInFailureText(error, generic: "There was an error creating your account. Please try again.")
                }
                return nil
            }

        }

    }

}
