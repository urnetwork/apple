//
//  LoginInitialViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/20.
//

import Foundation
import URnetworkSdk
import SwiftUI
import AuthenticationServices
import GoogleSignIn
import Combine

extension LoginInitialView {
    
    enum LoginAction: Equatable {
        case userAuth
        case apple
        case google
        case microsoft
        case x
        case solana
        case bittensor
    }
    
    @MainActor
    class ViewModel: ObservableObject {
        
        private var urApiService: UrApiServiceProtocol

        // the Google or Apple browser attempt in flight (direct-download
        // build): see startBrowserSso below
        let browserSsoAttempts = BrowserSsoAttemptStore()
        var browserSsoTimeoutTask: Task<Void, Never>?

        // the Microsoft or X attempt in the default browser (direct-download
        // build); the other builds run it in an authentication session
        let apiBrowserSignInAttempts = ApiBrowserSignInAttempts()

        // the single sign-on providers this build runs
        private let buildSsoProviders: [SsoProvider]

        /// The single sign-on stack the screen shows, in order: the providers
        /// the api completes that this build runs (SsoSignInStack). Until the
        /// api answers, and when its answer can't be read, the sdk's default
        /// list (Google and Apple).
        @Published private(set) var ssoProviders: [SsoProvider]
        
        @Published var userAuth: String = "" {
            didSet {
                isValidUserAuth = ValidationUtils.isValidUserAuth(userAuth)
                isInvalidPhone = !isValidUserAuth && SdkIsInvalidUserAuthPhone(userAuth)
                loginErrorMessage = nil
            }
        }

        @Published private(set) var isValidUserAuth: Bool = false

        // the field holds a phone number in a format the login does not send
        // (the sdk's IsInvalidUserAuthPhone): Get started stays enabled and
        // says how to write it instead of sending it (apple#193)
        @Published private(set) var isInvalidPhone: Bool = false
        
        @Published private(set) var activeLoginAction: LoginAction?
        
        var isCheckingUserAuth: Bool {
            activeLoginAction == .userAuth
        }
        
        var isLoginActionInFlight: Bool {
            activeLoginAction != nil
        }
        
        func setIsCheckingUserAuth(_ isChecking: Bool) -> Void {
            activeLoginAction = isChecking ? .userAuth : nil
        }
        
        func beginLoginAction(_ action: LoginAction) -> Bool {
            if activeLoginAction != nil {
                return false
            }
            
            loginErrorMessage = nil
            activeLoginAction = action
            return true
        }
        
        func endLoginAction(_ action: LoginAction) -> Void {
            if activeLoginAction == action {
                activeLoginAction = nil
            }
        }
        
        // TODO: deprecate this
        @Published private(set) var loginErrorMessage: String?
        
        func setLoginErrorMessage(_ message: String?) -> Void {
            loginErrorMessage = message
        }
        
        /**
         * Solana
         */
        @Published var presentSigninWithSolanaSheet: Bool = false
        
        func setPresentSigninWithSolanaSheet(_ present: Bool) -> Void {
            presentSigninWithSolanaSheet = present
        }
        
        @Published private(set) var isSigningMessage: Bool = false
        
        func setIsSigningMessage(_ isSigning: Bool) -> Void {
            isSigningMessage = isSigning
        }

        func finishSolanaAttempt(request: NetworkLoginRequest) {
            guard request.isCurrent else { return }
            isSigningMessage = false
            presentSigninWithSolanaSheet = false
            isSigningForCreateNetwork = false
        }

        /// A Solana wallet failure while the sheet waits on the wallet (to sign
        /// in, or for the second signature that creates the network): the
        /// attempt ends and its message, the sdk's words for the failure,
        /// shows under the sign-in methods. Once the sheet is closed (the user
        /// cancelled), a late failure says nothing.
        func failSolanaAttempt(_ failure: SolanaWalletFailure, request: NetworkLoginRequest) {
            guard request.isCurrent else { return }
            let waiting = presentSigninWithSolanaSheet
            finishSolanaAttempt(request: request)
            if waiting {
                setLoginErrorMessage(failure.message)
            }
        }

        @Published private(set) var solanaChallengeMessage: String?

        @Published var isSigningForCreateNetwork: Bool = false

        /// Fetches a fresh, server-issued wallet-auth challenge and stores its
        /// message template for the wallet to sign. Must be called again for
        /// every sign attempt — the server invalidates a challenge the moment
        /// it is checked, whether the check succeeds or fails.
        func prepareSolanaChallenge(walletAddress: String? = nil, request: NetworkLoginRequest? = nil) async -> Bool {
            guard request?.isCurrent != false else { return false }
            let args = SdkAuthWalletChallengeArgs()
            args.blockchain = "solana"
            if let walletAddress, !walletAddress.isEmpty {
                args.walletAddress = walletAddress
            }

            do {
                let result = try await urApiService.authWalletChallenge(args)
                guard request?.isCurrent != false else { return false }
                guard !result.messageTemplate.isEmpty else {
                    solanaChallengeMessage = nil
                    setLoginErrorMessage("There was an error connecting to the network")
                    return false
                }
                solanaChallengeMessage = result.messageTemplate
                return true
            } catch {
                guard request?.isCurrent != false else { return false }
                solanaChallengeMessage = nil
                setLoginErrorMessage("There was an error connecting to the network")
                return false
            }
        }

        /**
         * Bittensor: the SDK wallet-connect session (Talisman, TAO.com or WalletConnect).
         * Every sign attempt fetches a new challenge - the server invalidates
         * one the moment it is checked, whether the check succeeds or fails.
         */
        let bittensorConnector: BittensorWalletConnector
        private var bittensorConnectorChanges: AnyCancellable?

        let termsLink = "https://ur.io/terms"
        
        let domain = "LoginInitialViewModel"
        
        /// `buildSsoProviders` replaces this build's single sign-on providers
        /// in tests.
        init(urApiService: UrApiServiceProtocol, buildSsoProviders: [SsoProvider] = SsoSignInStack.buildProviders) {
            self.urApiService = urApiService
            self.buildSsoProviders = buildSsoProviders
            self.ssoProviders = SsoSignInStack.providers(apiMethods: nil, buildProviders: buildSsoProviders)
            self.bittensorConnector = BittensorWalletConnector(
                fetchChallenge: { args in
                    try await urApiService.authWalletChallenge(args)
                }
            )
            // the sign-in sheet follows the connector's stage
            bittensorConnectorChanges = bittensorConnector.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }
        
        /// Reads the single sign-on providers the api completes into the
        /// stack. A read that fails keeps what the stack shows.
        func refreshSsoProviders() async {
            do {
                let apiMethods = try await urApiService.getSignInMethods()
                ssoProviders = SsoSignInStack.providers(apiMethods: apiMethods, buildProviders: buildSsoProviders)
            } catch {
                print("[login] the sign-in methods could not be read: \(error.localizedDescription)")
            }
        }

        func authLogin(args: SdkAuthLoginArgs, request: NetworkLoginRequest? = nil) async -> AuthLoginResult {
                        
            guard request?.isCurrent != false else { return .failure(CancellationError()) }
            do {
                let result = try await urApiService.authLogin(args)
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                return result
                
            } catch {
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                return .failure(error)
            }
            
        }        
    }
}

// MARK: Handle UserAuth Login
extension LoginInitialView.ViewModel {
    
    // func getStarted() async -> AuthLoginResult {
    func getStarted() -> Result<SdkAuthLoginArgs, Error> {
        
        if isLoginActionInFlight {
            return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "Auth login already in progress"]))
        }
        
        if !isValidUserAuth {
            return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "Form invalid"]))
        }
        
        let args = SdkAuthLoginArgs()
        args.userAuth = userAuth
        
        return .success(args)
        
    }
    
}

// MARK: Handle Apple Login
extension LoginInitialView.ViewModel {
    
    func createAppleAuthLoginArgs(_ result: Result<ASAuthorization, any Error>) -> Result<SdkAuthLoginArgs, Error> {
        
        switch result {
            
            case .success(let authResults):
                
                // get the id token to use as authJWT
                switch authResults.credential {
                    case let credential as ASAuthorizationAppleIDCredential:
                    
                    guard let idToken = credential.identityToken else {
                        return .failure(LoginError.appleLoginFailed)
                    }
                    
                    guard let idTokenString = String(data: idToken, encoding: .utf8) else {
                        return .failure(LoginError.appleLoginFailed)
                    }
                        
                    let args = SdkAuthLoginArgs()
                    args.authJwt = idTokenString
                    args.authJwtType = "apple"
                    
                    return .success(args)

                default:
                        
                    return .failure(LoginError.appleLoginFailed)
                }
                
            
            case .failure(let error):
                print("Authorisation failed: \(error.localizedDescription)")
                return .failure(error)
            
        }
        
    }
    
}

// MARK: handle Google login result
extension LoginInitialView.ViewModel {
    
    func createGoogleAuthLoginArgs(_ result: GIDSignInResult?) -> Result<SdkAuthLoginArgs, Error> {
        
        guard let result = result else {
            return .failure(LoginError.googleNoResult)
        }
        
        guard let idTokenString = result.user.idToken?.tokenString else {
            return .failure(LoginError.googleNoIdToken)
        }
        
        let args = SdkAuthLoginArgs()
        args.authJwt = idTokenString
        args.authJwtType = "google"
        
        return .success(args)
        
    }
    
}

// MARK: Sign in with Microsoft or X (ApiBrowserSignIn)
extension LoginInitialView.ViewModel {

    /// The login args for a Microsoft or X identity token, which continue as
    /// the Google token's do, the new network included.
    func createApiBrowserAuthLoginArgs(_ provider: ApiBrowserSignInProvider, idToken: String) -> SdkAuthLoginArgs {
        let args = SdkAuthLoginArgs()
        args.authJwt = idToken
        args.authJwtType = provider.authJwtType
        return args
    }
}

// MARK: the single sign-on stack's login actions
extension SsoProvider {
    /// The login action a provider's sign-in holds while it is in flight.
    var loginAction: LoginInitialView.LoginAction {
        switch self {
        case .google:
            return .google
        case .apple:
            return .apple
        case .microsoft:
            return .microsoft
        case .x:
            return .x
        }
    }
}

extension ApiBrowserSignInProvider {
    /// The login action an attempt holds while the browser is open.
    var loginAction: LoginInitialView.LoginAction {
        ssoProvider.loginAction
    }
}

// MARK: Solana Sign in
extension LoginInitialView.ViewModel {
    func createSolanaAuthLoginArgs(message: String, signature: String, publicKey: String) -> Result<SdkAuthLoginArgs, Error> {

        let args = SdkAuthLoginArgs()
        let walletAuth = SdkWalletAuthArgs()
        walletAuth.blockchain = SdkSOL
        walletAuth.message = message
        walletAuth.signature = signature
        walletAuth.publicKey = publicKey

        args.walletAuth = walletAuth

        return .success(args)

    }
}

// MARK: Bittensor Sign in
extension LoginInitialView.ViewModel {
    /// The login args for a proof the SDK session accepted (the ss58 address,
    /// the issued challenge, the 0x sr25519 signature).
    func createBittensorAuthLoginArgs(_ proof: BittensorWalletProofInfo) -> SdkAuthLoginArgs {

        let args = SdkAuthLoginArgs()
        let walletAuth = SdkWalletAuthArgs()
        walletAuth.blockchain = SdkTAO
        walletAuth.message = proof.message
        walletAuth.signature = proof.signature
        walletAuth.publicKey = proof.address

        args.walletAuth = walletAuth
        // a signature from another account than the address comes back as
        // result.error.code (a 401 error otherwise)
        args.resultErrors = true

        return args

    }
}

/// What a refused Bittensor sign-in shows instead of the generic line: a
/// signature pasted from `walletId` that is not from the entered address (the
/// server's signature_mismatch), in that wallet's words. nil for any other
/// answer, and for a wallet that signed itself (a browser bridge).
func bittensorSignInFailureText(_ result: AuthLoginResult, walletId: String, platform: String = BittensorWallet.platform) -> String? {
    guard case .failure(let error) = result, error is WalletSignatureMismatchError else {
        return nil
    }
    return BittensorWallet.signatureMismatchText(walletId: walletId, platform: platform)
}

// MARK: Browser sign in (Google and Apple without a native flow: the
// direct-download build, BrowserSso)
extension BrowserSsoProvider {
    /// The login action a browser attempt holds while the browser is open.
    var loginAction: LoginInitialView.LoginAction {
        switch self {
        case .google:
            return .google
        case .apple:
            return .apple
        }
    }
}

extension LoginInitialView.ViewModel {

    /// Starts a browser attempt: a fresh state + nonce, and the provider's
    /// authorize url for the view to open. Nil without an api origin (the
    /// attempt is not kept). The attempt expires on its own after
    /// BrowserSso.attemptTimeout: `onTimeout` runs then, on the main actor,
    /// unless a return ended the attempt first.
    func startBrowserSso(_ provider: BrowserSsoProvider, apiUrl: String, onTimeout: @escaping @MainActor () -> Void) -> URL? {
        let attempt = browserSsoAttempts.begin(provider)
        guard let url = BrowserSso.authorizeURL(provider, apiUrl: apiUrl, state: attempt.state, nonce: attempt.nonce) else {
            browserSsoAttempts.cancel()
            return nil
        }
        browserSsoTimeoutTask?.cancel()
        let timeout = browserSsoAttempts.timeout
        browserSsoTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let self, self.browserSsoAttempts.pending == attempt else {
                return
            }
            self.browserSsoAttempts.cancel()
            onTimeout()
        }
        return url
    }

    /// Drops the attempt in flight (the browser could not be opened, the
    /// view went away).
    func cancelBrowserSso() {
        browserSsoTimeoutTask?.cancel()
        browserSsoTimeoutTask = nil
        browserSsoAttempts.cancel()
    }

    /// The api's return for the attempt in flight: accepted exactly once,
    /// only with the minted state echoed and a token minted for the nonce.
    /// The login args carry the identity token the way the native flows'
    /// do (auth_jwt + auth_jwt_type).
    func createBrowserSsoAuthLoginArgs(_ ssoReturn: BrowserSso.Return) -> Result<SdkAuthLoginArgs, BrowserSso.Failure> {
        let verdict = browserSsoAttempts.take(ssoReturn)
        if browserSsoAttempts.pending == nil {
            browserSsoTimeoutTask?.cancel()
            browserSsoTimeoutTask = nil
        }
        switch verdict {
        case .success(let idToken):
            let args = SdkAuthLoginArgs()
            args.authJwt = idToken
            args.authJwtType = ssoReturn.provider.rawValue
            return .success(args)
        case .failure(let failure):
            return .failure(failure)
        }
    }

    /// Ends whichever browser attempt's login action is active.
    func endBrowserSsoLoginAction() {
        if let action = activeLoginAction, action == .google || action == .apple {
            endLoginAction(action)
        }
    }
}
