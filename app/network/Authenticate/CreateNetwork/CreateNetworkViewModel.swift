//
//  CreateNetworkViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import Foundation
import URnetworkSdk
import SwiftUI

/// Hears that the sdk's network name check changed, on an sdk thread.
private class NetworkNameCheckChangeListener: NSObject, SdkNetworkNameCheckListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func networkNameCheckChanged(_ snapshot: SdkNetworkNameCheckSnapshot?) {
        callback()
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
    if ApiFailure.of(error)?.outcomeUnknown == true {
        // the sdk sends the same sign-up again as the first one (api_sign_up_resume.go)
        return String(localized: "We couldn't confirm your account was created. Try again without changing anything: if it was created, you'll be signed in to it.")
    }
    return "There was an error creating your network. Please try again."
}

extension CreateNetworkView {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        private let urApiService: UrApiServiceProtocol
        // The sdk's network name check: it debounces, checks, times out and
        // re-runs a failed check, and decides whether the name allows create
        // (sdk network_name_check.go). The form draws its state.
        private var networkNameValidationVc: SdkNetworkNameValidationViewController?
        private var networkNameCheckSub: SdkSubProtocol?
        static let networkNameTooShort: LocalizedStringKey = "Network names must be 6 characters or more"
        static let networkNameUnavailable: LocalizedStringKey = "This network name is already taken"
        static let networkNameCheckFailed: LocalizedStringKey = "Couldn't check availability. You can still continue."
        static let networkNameAvailable: LocalizedStringKey = "Nice! This network name is available"
        private let domain = "CreateNetworkView.ViewModel"
        
        private var authType: AuthType
        
        // `networkName` is the name the field starts with, checked as a typed
        // one is: the server's suggestion for the sign-up (a new X account:
        // the X handle), "" for none. `checksNetworkName` false opens no name
        // check, for tests that draw a snapshot themselves
        // (applyNetworkNameCheck)
        init(
            api: SdkApi,
            urApiService: UrApiServiceProtocol,
            authType: AuthType,
            networkName: String = "",
            checksNetworkName: Bool = true
        ) {
            self.urApiService = urApiService
            self.authType = authType
            self.referralEntry = ReferralCodeEntry(entry: urApiService.newReferralCodeEntry())
            
            if checksNetworkName {
                let networkNameValidationVc = SdkNetworkNameValidationViewController(api)
                self.networkNameValidationVc = networkNameValidationVc
                // each change, heard on an sdk thread, is drawn on the main
                // thread from the state the check is in by then
                networkNameCheckSub = networkNameValidationVc?.add(NetworkNameCheckChangeListener { [weak self] in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            self?.applyCurrentNetworkNameCheck()
                        }
                    }
                })
            }
            
            setNetworkNameSupportingText(ViewModel.networkNameTooShort)

            // the field stays editable: a later edit checks again
            let suggestedNetworkName = networkName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !suggestedNetworkName.isEmpty {
                self.networkName = suggestedNetworkName
                self.checkNetworkName()
            }
        }
        
        deinit {
            networkNameCheckSub?.close()
            networkNameValidationVc?.close()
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
        
        /// The sdk's name check state (SdkNetworkNameCheckState*).
        @Published private(set) var networkNameCheckState: String = SdkNetworkNameCheckStateEmpty
        
        /// The name may go to network create: available, or its check failed
        /// (network create checks the name again on the server).
        @Published private(set) var networkNameAllowsCreate: Bool = false
        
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
        
        /// The optional referral code, always visible above Continue: the
        /// sdk's field checks it, and the create call carries its createCode.
        let referralEntry: ReferralCodeEntry

        private func setNetworkNameSupportingText(_ text: LocalizedStringKey) {
            networkNameSupportingText = text
        }
        
        
        private func validateForm() {
            // todo - need to update validation to handle jwtAuth too (no password)
            // the sdk's name check allows create (a failed check does too: the
            // server checks the name again)
            formIsValid = networkNameAllowsCreate &&
                            (
                                // if auth type is password, check password length
                                (authType == .password && SdkPasswordLongEnough(password))
                                // otherwise, no need to check password length
                                || (authType == .apple || authType == .google || authType == .microsoft || authType == .x || authType == .solana)
                            ) &&
                            termsAgreed
        }
        
        // every edit: the sdk debounces, re-runs and times out the check
        private func checkNetworkName() {
            networkNameValidationVc?.setNetworkName(networkName)
            applyCurrentNetworkNameCheck()
        }
        
        private func applyCurrentNetworkNameCheck() {
            guard let snapshot = networkNameValidationVc?.getNetworkNameCheck() else {
                return
            }
            applyNetworkNameCheck(snapshot)
        }
        
        /// Draws the sdk's name check: the supporting text, the field's
        /// validation style and whether the form may be submitted.
        func applyNetworkNameCheck(_ snapshot: SdkNetworkNameCheckSnapshot) {
            networkNameCheckState = snapshot.state
            networkNameAllowsCreate = snapshot.allowsCreate
            
            switch snapshot.state {
            case SdkNetworkNameCheckStateChecking:
                networkNameValidationState = .validating
            case SdkNetworkNameCheckStateAvailable:
                setNetworkNameSupportingText(ViewModel.networkNameAvailable)
                networkNameValidationState = .valid
            case SdkNetworkNameCheckStateUnavailable:
                setNetworkNameSupportingText(ViewModel.networkNameUnavailable)
                networkNameValidationState = .invalid
            case SdkNetworkNameCheckStateFailed:
                // not a verdict on the name, so not styled as an error
                setNetworkNameSupportingText(ViewModel.networkNameCheckFailed)
                networkNameValidationState = .notChecked
            default:
                // empty or too short
                setNetworkNameSupportingText(ViewModel.networkNameTooShort)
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
