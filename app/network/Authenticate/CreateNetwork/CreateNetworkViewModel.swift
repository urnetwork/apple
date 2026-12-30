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

/// The server refused a sign-up after another request of it got no answer: the
/// refusal may be about the account that the first request made, so the screen
/// leads to that account instead of showing it.
enum SignUpMayExistError: Error, Equatable {
    /// the account signs in with this email or phone and a password
    case signsInWithPassword(userAuth: String)
    /// the account signs in another way, or couldn't be looked for
    case signsIn
    /// only the wallet's next sign-in, which signs a new challenge, can tell
    case walletSignsInAgain

    var text: String {
        switch self {
        case .signsInWithPassword, .signsIn:
            return String(localized: "Your account may already have been created. Sign in to continue.")
        case .walletSignsInAgain:
            return String(localized: "Your account may already have been created. Sign in with your wallet again to continue.")
        }
    }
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
    if let mayExist = error as? SignUpMayExistError {
        return mayExist.text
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
    if ApiFailure.of(error)?.retryShortly == true {
        return String(localized: "The service is busy right now. Try again in a moment.")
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
        // (applyNetworkNameCheck). A sign-up with `userAuth`, an email or a
        // phone number, that still waits from an earlier visit is offered to
        // finish
        init(
            api: SdkApi,
            urApiService: UrApiServiceProtocol,
            authType: AuthType,
            userAuth: String? = nil,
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

            if authType == .password, let userAuth {
                offerWaitingSignUp(userAuth: userAuth)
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

        /// A sign-up without an answer waits: the form holds what it sent, since
        /// the sdk resumes the same request alone, and Continue sends it again.
        @Published private(set) var detailsHeld: Bool = false

        /// The password is held too: it was typed here. No app keeps one, so for
        /// a sign-up from an earlier visit it is typed again.
        @Published private(set) var passwordHeld: Bool = false

        /// Continue waits a few seconds: the first request may still run, or the
        /// server is busy.
        @Published private(set) var isHeld: Bool = false

        /// A sign-up without an answer may have made the account: a refusal may
        /// then be about that account.
        private var mayBeMade = false

        /// Its request, which Continue sends again as it was: one built from
        /// the form anew could differ, by a referral code checked meanwhile.
        private var unansweredArgs: SdkNetworkCreateArgs?

        /// The referral code that a waiting sign-up from an earlier visit sent,
        /// as it was: a check could make another of the same field.
        private var waitingReferralCode = ""

        /// The network that this form made, or found: Continue only signs in to
        /// it. A second create would be refused for the person's own network.
        private var createdJwt: String?

        private var detailsHeldTask: Task<Void, Never>?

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
        
        // every edit: the sdk debounces, re-runs and times out the check. A held
        // name is a waiting sign-up's own: a check would call it taken
        private func checkNetworkName() {
            guard !detailsHeld else {
                return
            }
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
        
        /// A sign-up with this email or phone from an earlier visit waits: the
        /// form shows what it sent, and Continue with the same password finishes
        /// it. A provider's token and a wallet's signature are new at each visit,
        /// so theirs never resume.
        private func offerWaitingSignUp(userAuth: String) {
            let userAuth = userAuth.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let waiting = urApiService.pendingSignUp(seedphrase: false), !userAuth.isEmpty,
                  waiting.userAuth.caseInsensitiveCompare(userAuth) == .orderedSame else {
                return
            }
            mayBeMade = true
            holdDetails(for: waiting.remainingMillis, password: false)
            networkName = waiting.networkName
            networkNameAllowsCreate = true
            setNetworkNameSupportingText("")
            termsAgreed = true
            productUpdates = !waiting.productUpdatesOptOut
            waitingReferralCode = waiting.referralCode
            if !waiting.referralCode.isEmpty {
                referralEntry.code = waiting.referralCode
                referralEntry.checkNow()
            }
            createNetworkErrorMessage = String(localized: "Your account may already be created. To finish, enter the same password and continue.")
        }

        /// Holds the form while the sdk still resumes the sign-up.
        private func holdDetails(for millis: Int64, password: Bool) {
            detailsHeld = true
            passwordHeld = password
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
            detailsHeld = false
            passwordHeld = false
        }

        /// The server said what became of the sign-up: none waits.
        private func answered() {
            mayBeMade = false
            unansweredArgs = nil
            freeDetails()
        }

        private func holdContinue(_ failure: ApiFailure?) {
            guard let millis = failure?.holdMillis, 0 < millis else {
                return
            }
            isHeld = true
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(millis) * 1_000_000)
                self?.isHeld = false
            }
        }

        /// What a create that ended with `error` is for the person. `resumed`:
        /// the request was the waiting one again, byte for byte, so a refusal is
        /// its first copy's own.
        private func failed(_ error: Error, args: SdkNetworkCreateArgs, resumed: Bool) async -> LoginNetworkResult {
            if error is NetworkCreateError {
                if mayBeMade, !resumed {
                    return await lookForAccount(args, refusal: error)
                }
                answered()
                return .failure(error)
            }
            let failure = ApiFailure.of(error)
            holdContinue(failure)
            if failure?.outcomeUnknown == true {
                mayBeMade = true
                unansweredArgs = args
                if let waiting = urApiService.pendingSignUp(seedphrase: false) {
                    holdDetails(for: waiting.remainingMillis, password: true)
                } else {
                    freeDetails()
                }
            }
            return .failure(error)
        }

        /// Whose account is the refusal about? The sign-in of this sign-up's
        /// email, phone or provider tells.
        private func lookForAccount(_ args: SdkNetworkCreateArgs, refusal: Error) async -> LoginNetworkResult {
            if args.walletAuth != nil {
                answered()
                return .failure(SignUpMayExistError.walletSignsInAgain)
            }
            let signIn = SdkAuthLoginArgs()
            if args.userAuth.isEmpty {
                signIn.authJwt = args.authJwt
                signIn.authJwtType = args.authJwtType
            } else {
                signIn.userAuth = args.userAuth
            }
            let found: AuthLoginResult
            do {
                found = try await urApiService.authLogin(signIn)
            } catch {
                found = .failure(error)
            }
            switch found {
            case .login(let jwt):
                answered()
                createdJwt = jwt
                return .successWithJwt(jwt)
            case .promptPassword:
                answered()
                return .failure(SignUpMayExistError.signsInWithPassword(userAuth: args.userAuth))
            case .create:
                // no account: the refusal is about this sign-up
                answered()
                return .failure(refusal)
            case .incorrectAuth, .verificationRequired:
                answered()
                return .failure(SignUpMayExistError.signsIn)
            case .failure:
                // still not known: the next refusal is looked into again
                freeDetails()
                return .failure(SignUpMayExistError.signsIn)
            }
        }

        /// The create's request, from the form.
        private func createArgs(
            userAuth: String?,
            authJwt: String?,
            authType: String?,
            walletAuth: SdkWalletAuthArgs?
        ) -> SdkNetworkCreateArgs {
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

            if detailsHeld, !passwordHeld {
                args.referralCode = waitingReferralCode
            } else if let referralCode = referralEntry.createCode {
                args.referralCode = referralCode
            }
            return args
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
            
            if isHeld {
                return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "Network creation waits"]))
            }
            
            self.createNetworkErrorMessage = nil

            if let createdJwt {
                return .successWithJwt(createdJwt)
            }

            self.isCreatingNetwork = true

            // the sign-up without an answer again, while the sdk resumes it
            let resent = passwordHeld && urApiService.pendingSignUp(seedphrase: false) != nil ? unansweredArgs : nil
            let args = resent ?? createArgs(userAuth: userAuth, authJwt: authJwt, authType: authType, walletAuth: walletAuth)

            do {
                let result = try await urApiService.createNetwork(args)
                switch result {
                case .successWithJwt(let jwt):
                    answered()
                    createdJwt = jwt
                case .successWithVerificationRequired:
                    answered()
                case .failure:
                    break
                }
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isCreatingNetwork = false
                return result

            } catch {
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                let result = await failed(error, args: args, resumed: resent != nil)
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isCreatingNetwork = false
                
                return result
            }
            
        }
        
    }
    
}
