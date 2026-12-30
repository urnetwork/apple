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

        /// A sign-up without an answer waits: the form holds what it sent. The
        /// account and its recovery phrase may exist, and only the same request
        /// again answers with them.
        @Published private(set) var detailsHeld: Bool = false

        /// Create Account waits a few seconds: the first request may still run,
        /// or the server is busy.
        @Published private(set) var isHeld: Bool = false

        /// What the waiting sign-up sent, which the next try sends again,
        /// whatever the form says: other details make a second account.
        private var waitingDetails: (referralCode: String?, productUpdatesOptOut: Bool)?

        private var detailsHeldTask: Task<Void, Never>?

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
            offerWaitingSignUp()
        }

        /// The sdk keeps a sign-up without an answer across a restart too: the
        /// form shows what it sent, and Create Account finishes it.
        private func offerWaitingSignUp() {
            guard let waiting = urApiService.pendingSignUp(seedphrase: true) else {
                return
            }
            termsAgreed = true
            productUpdates = !waiting.productUpdatesOptOut
            if !waiting.referralCode.isEmpty {
                referralEntry.code = waiting.referralCode
                referralEntry.checkNow()
            }
            hold((waiting.referralCode, waiting.productUpdatesOptOut), for: waiting.remainingMillis)
            errorMessage = String(localized: "Your account may already be created. To finish, try again without changing anything: its recovery phrase will be shown.")
        }

        /// Holds the form while the sdk still resumes the sign-up.
        private func hold(_ details: (referralCode: String?, productUpdatesOptOut: Bool), for millis: Int64) {
            waitingDetails = details
            detailsHeld = true
            detailsHeldTask?.cancel()
            detailsHeldTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, millis)) * 1_000_000)
                if !Task.isCancelled {
                    self?.freeDetails()
                }
            }
        }

        private func freeDetails() {
            detailsHeldTask?.cancel()
            detailsHeldTask = nil
            waitingDetails = nil
            detailsHeld = false
        }

        private func holdCreate(_ failure: ApiFailure?) {
            guard let millis = failure?.holdMillis, 0 < millis else {
                return
            }
            isHeld = true
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(millis) * 1_000_000)
                self?.isHeld = false
            }
        }

        func setErrorMessage(_ message: String?) {
            errorMessage = message
        }

        private func validateForm() {
            formIsValid = termsAgreed && !isCreatingAccount
        }

        func createInstantAccount(request: NetworkLoginRequest? = nil) async -> (jwt: String, seedphrase: String)? {

            if let request, !request.isCurrent { return nil }
            if isCreatingAccount || isHeld {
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

            let details = waitingDetails
                ?? (referralCode: referralEntry.createCode, productUpdatesOptOut: !productUpdates)

            do {
                let result = try await urApiService.createInstantAccount(
                    referralCode: details.referralCode,
                    productUpdatesOptOut: details.productUpdatesOptOut
                )
                freeDetails()
                guard request?.isCurrent != false else { return nil }
                return result
            } catch {
                guard request?.isCurrent != false else { return nil }
                // the account's cap of active sessions says how to free one,
                // and a refusal says why in the server's words
                // (signInFailureText, the sdk's SignInErrorText)
                holdCreate(ApiFailure.of(error))
                if error is NetworkCreateError {
                    freeDetails()
                }
                if ApiFailure.of(error)?.outcomeUnknown == true {
                    // the next try is answered as the first one, with its
                    // recovery phrase (the sdk's api_sign_up_resume.go)
                    errorMessage = String(localized: "We couldn't confirm your account was created. Try again now without changing anything: if it was created, its recovery phrase will be shown.")
                    if let waiting = urApiService.pendingSignUp(seedphrase: true) {
                        hold(details, for: waiting.remainingMillis)
                    } else {
                        freeDetails()
                    }
                } else {
                    errorMessage = signInFailureText(error, generic: "There was an error creating your account. Please try again.")
                }
                return nil
            }

        }

    }

}
