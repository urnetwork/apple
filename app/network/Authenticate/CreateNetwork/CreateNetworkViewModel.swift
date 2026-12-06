//
//  CreateNetworkViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import Foundation
import URnetworkSdk
import SwiftUI

private class NetworkCheckCallback: SdkCallback<SdkNetworkCheckResult, SdkNetworkCheckCallbackProtocol>, SdkNetworkCheckCallbackProtocol {
    func result(_ result: SdkNetworkCheckResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

enum AuthType {
    case password
    case apple
    case google
    case microsoft
    case x
    case solana
}

/// The message shown when creating the network fails: the server's reason
/// when it refused the create in words a person can read, otherwise the
/// generic error; a bare code or nothing reads as the generic error
/// (SignInRefusal.swift). A taken name submitted while the availability check
/// was failing is caught here. A wallet signature pasted from
/// `bittensorWalletId` that is not from the entered address says so in that
/// wallet's words, and the account's cap of active sessions in the app's
/// (SessionLimitReachedError).
func createNetworkFailureMessage(_ error: Error, bittensorWalletId: String? = nil) -> String {
    if let message = SessionLimitReachedError.message(for: error) {
        return message
    }
    if case NetworkCreateError.signatureMismatch(let message) = error {
        if let text = BittensorWallet.signatureMismatchText(walletId: bittensorWalletId) {
            return text
        }
        let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty {
            return reason
        }
    }
    if case NetworkCreateError.refused(let message) = error, let reason = signInRefusalText(message) {
        return reason
    }
    return "There was an error creating your network. Please try again."
}

extension CreateNetworkView {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        private let urApiService: UrApiServiceProtocol
        private var networkNameValidationVc: SdkNetworkNameValidationViewController?
        private var networkNameCheck: NetworkNameCheck?
        static let networkNameTooShort: LocalizedStringKey = "Network names must be 6 characters or more"
        static let networkNameUnavailable: LocalizedStringKey = "This network name is already taken"
        static let networkNameCheckFailed: LocalizedStringKey = "Couldn't check availability. You can still continue."
        static let networkNameAvailable: LocalizedStringKey = "Nice! This network name is available"
        private static let minPasswordLength = 12
        private let domain = "CreateNetworkView.ViewModel"
        
        private var authType: AuthType
        
        // `networkName` is the name the field starts with, checked as a typed
        // one is: the server's suggestion for the sign-up (a new X account:
        // the X handle), "" for none. `checkNetworkName` and `schedule`
        // replace the online check and the main queue timers in tests
        init(
            api: SdkApi,
            urApiService: UrApiServiceProtocol,
            authType: AuthType,
            networkName: String = "",
            checkNetworkName: NetworkNameCheck.Check? = nil,
            schedule: @escaping NetworkNameCheck.Schedule = ViewModel.scheduleOnMain
        ) {
            self.urApiService = urApiService
            self.authType = authType
            self.referralEntry = ReferralCodeEntry(validate: { code in
                try await urApiService.validateReferralCode(code)
            })
            
            let check: NetworkNameCheck.Check
            if let checkNetworkName {
                check = checkNetworkName
            } else {
                let networkNameValidationVc = SdkNetworkNameValidationViewController(api)
                self.networkNameValidationVc = networkNameValidationVc
                check = { networkName, onResult in
                    ViewModel.checkOnline(networkNameValidationVc, networkName: networkName, onResult: onResult)
                }
            }
            
            networkNameCheck = NetworkNameCheck(
                check: check,
                schedule: schedule,
                onStateChange: { [weak self] state in
                    self?.applyNetworkNameCheck(state)
                }
            )
            
            setNetworkNameSupportingText(ViewModel.networkNameTooShort)

            // the field stays editable: a later edit checks again
            let suggestedNetworkName = networkName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !suggestedNetworkName.isEmpty {
                self.networkName = suggestedNetworkName
                self.checkNetworkName()
            }
        }
        
        /// Runs `action` on the main queue after `delay`; the returned
        /// function cancels it.
        nonisolated static func scheduleOnMain(_ delay: TimeInterval, _ action: @escaping () -> Void) -> () -> Void {
            let workItem = DispatchWorkItem(block: action)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
            return { workItem.cancel() }
        }
        
        /// One online availability check. An error or a missing result answers
        /// nil, which the name check treats as failed, not as a taken name.
        nonisolated private static func checkOnline(
            _ networkNameValidationVc: SdkNetworkNameValidationViewController?,
            networkName: String,
            onResult: @escaping (Bool?) -> Void
        ) {
            guard let networkNameValidationVc else {
                onResult(nil)
                return
            }
            let callback = NetworkCheckCallback { result, error in
                DispatchQueue.main.async {
                    if let error = error {
                        print("error checking network name: \(error.localizedDescription)")
                        onResult(nil)
                        return
                    }
                    onResult(result?.available)
                }
            }
            networkNameValidationVc.networkCheck(networkName, callback: callback)
        }
        
        @Published var networkName: String = "" {
            didSet {
                if oldValue != networkName {
                    createNetworkErrorMessage = nil
                    checkNetworkName()
                }
            }
        }
        
        @Published private(set) var networkNameValidationState: ValidationState = .notChecked
        
        @Published private(set) var networkNameCheckState: NetworkNameCheckState = .empty
        
        @Published var password: String = "" {
            didSet {
                createNetworkErrorMessage = nil
                validateForm()
            }
        }
        
        @Published private(set) var formIsValid: Bool = false
        
        @Published private(set) var networkNameSupportingText: LocalizedStringKey = ""
        
        /// The sign-up form's "Periodic product updates" switch, on by default.
        @Published var productUpdates: Bool = true

        @Published var termsAgreed: Bool = false {
            didSet {
                createNetworkErrorMessage = nil
                validateForm()
            }
        }
        
        @Published private(set) var isCreatingNetwork: Bool = false
        
        @Published private(set) var createNetworkErrorMessage: String?
        
        func setCreateNetworkErrorMessage(_ message: String?) {
            createNetworkErrorMessage = message
        }
        
        /// The optional referral code, always visible above Continue: typing
        /// checks it, and the create call carries its createCode.
        let referralEntry: ReferralCodeEntry

        private func setNetworkNameSupportingText(_ text: LocalizedStringKey) {
            networkNameSupportingText = text
        }
        
        
        private func validateForm() {
            // todo - need to update validation to handle jwtAuth too (no password)
            // a failed availability check allows create: the server checks the name again
            formIsValid = networkNameCheckState.allowsCreate &&
                            (
                                // if auth type is password, check password length
                                (authType == .password && password.count >= ViewModel.minPasswordLength)
                                // otherwise, no need to check password length
                                || (authType == .apple || authType == .google || authType == .microsoft || authType == .x || authType == .solana)
                            ) &&
                            termsAgreed
        }
        
        // debounced, retried and timed out by NetworkNameCheck
        private func checkNetworkName() {
            networkNameCheck?.validate(networkName)
        }
        
        /// Shows a name check state: the supporting text, the field's
        /// validation style and whether the form may be submitted.
        private func applyNetworkNameCheck(_ state: NetworkNameCheckState) {
            networkNameCheckState = state
            
            switch state {
            case .empty, .tooShort:
                setNetworkNameSupportingText(ViewModel.networkNameTooShort)
                networkNameValidationState = .notChecked
            case .checking:
                networkNameValidationState = .validating
            case .available:
                setNetworkNameSupportingText(ViewModel.networkNameAvailable)
                networkNameValidationState = .valid
            case .unavailable:
                setNetworkNameSupportingText(ViewModel.networkNameUnavailable)
                networkNameValidationState = .invalid
            case .failed:
                // not a verdict on the name, so not styled as an error
                setNetworkNameSupportingText(ViewModel.networkNameCheckFailed)
                networkNameValidationState = .notChecked
            }
            
            validateForm()
        }
        
        func createNetwork(
            userAuth: String?,
            authJwt: String?,
            authType: String?,
            walletAuth: SdkWalletAuthArgs?,
            request: NetworkLoginRequest? = nil
        ) async -> LoginNetworkResult {
            
            if !formIsValid {
                return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "Create network form is invalid"]))
            }
            
            if let request, !request.isCurrent { return .failure(CancellationError()) }
            if isCreatingNetwork {
                return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "Network creation already in progress"]))
            }
            
            self.createNetworkErrorMessage = nil
            self.isCreatingNetwork = true
            
            do {
                
                let args = SdkNetworkCreateArgs()
                args.userName = ""
                args.networkName = networkName.trimmingCharacters(in: .whitespacesAndNewlines)
                args.terms = termsAgreed
                // the sign-up form's "Periodic product updates" switch; off = opted out
                args.productUpdatesOptOut = !productUpdates
                args.verifyOtpNumeric = true


                if let userAuth = userAuth {
                    args.userAuth = userAuth
                    args.password = password
                }

                if let authJwt, let authType {
                    args.authJwt = authJwt
                    args.authJwtType = authType
                }

                if let walletAuth {
                    args.walletAuth = walletAuth
                    // a signature from another account than the address comes
                    // back as result.error.code (a 401 error otherwise)
                    args.resultErrors = true
                }

                if let referralCode = referralEntry.createCode {
                    args.referralCode = referralCode
                }
                
                let result = try await urApiService.createNetwork(args)
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isCreatingNetwork = false
                return result

            } catch {
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isCreatingNetwork = false
                
                return .failure(error)
            }
            
        }
        
    }
    
}
