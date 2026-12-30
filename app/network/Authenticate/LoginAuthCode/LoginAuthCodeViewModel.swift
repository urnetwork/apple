//
//  LoginAuthCodeViewModel.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

extension LoginAuthCodeView {

    @MainActor
    class ViewModel: ObservableObject {

        private var urApiService: UrApiServiceProtocol

        @Published var authCode: String = "" {
            didSet {
                loginFailed = false
                sessionLimitReached = false
                refusalWords = nil
            }
        }

        @Published private(set) var isLoading: Bool = false

        @Published private(set) var loginFailed: Bool = false

        /// with loginFailed: the account's cap of active sessions refused the
        /// sign-in (SessionLimitReachedError), not the code
        @Published private(set) var sessionLimitReached: Bool = false

        /// with loginFailed: the server's words for its refusal
        /// (signInErrorWords, the sdk's SignInErrorText), or that nobody can
        /// tell whether the sign-in went through; nil for this screen's line
        @Published private(set) var refusalWords: String?

        init(urApiService: UrApiServiceProtocol) {
            self.urApiService = urApiService
        }

        func authCodeLogin(request: NetworkLoginRequest? = nil) async -> Result<SdkAuthCodeLoginResult, Error> {

            if let request, !request.isCurrent { return .failure(CancellationError()) }
            if self.isLoading {
                return .failure(LoginError.inProgress)
            }

            let args = SdkAuthCodeLoginArgs()
            args.authCode = self.authCode

            do {
                self.isLoading = true

                let result = try await urApiService.authCodeLogin(args)
                guard request?.isCurrent != false else { return .failure(CancellationError()) }

                self.isLoading = false
                self.loginFailed = false
                self.sessionLimitReached = false
                self.refusalWords = nil

                return .success(result)

            } catch {
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isLoading = false
                if ApiFailure.of(error)?.outcomeUnknown == true {
                    // it may be used up: a new one goes in, and an old one's
                    // line goes with it, so before the lines below
                    self.authCode = ""
                }
                self.loginFailed = true
                self.sessionLimitReached = error is SessionLimitReachedError
                self.refusalWords = signInErrorWords(for: error)
                    ?? (ApiFailure.of(error)?.outcomeUnknown == true
                        ? String(localized: "We couldn't confirm the sign-in. The code may have been used: get a new code and try again.")
                        : nil)
                return .failure(error)
            }
        }
    }
}
