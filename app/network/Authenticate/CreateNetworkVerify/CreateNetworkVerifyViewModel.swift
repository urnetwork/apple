//
//  CreateNetworkVerifyViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/27.
//

import Foundation
import URnetworkSdk
import SwiftUI
import Combine

// for verifying the OTP
private class AuthVerifyCallback: OneShotSdkCallback<SdkAuthVerifyResult, SdkAuthVerifyCallbackProtocol>, SdkAuthVerifyCallbackProtocol {
    func result(_ result: SdkAuthVerifyResult?, err: Error?) {
        handleResult(result, err: err)
    }
}


// For resending the OTP
private class AuthVerifySendCallback: OneShotSdkCallback<SdkAuthVerifySendResult, SdkAuthVerifySendCallbackProtocol>, SdkAuthVerifySendCallbackProtocol {
    func result(_ result: SdkAuthVerifySendResult?, err: Error?) {
        handleResult(result, err: err)
    }
}


extension CreateNetworkVerifyView {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        private var api: SdkApi?
        
        private var userAuth: String
        
        let codeCount = 6
        
        @Published var otp: String = "" {
            didSet {
                otpErrorMessage = nil
            }
        }
        
        @Published private(set) var isSubmitting: Bool = false
        
        @Published private(set) var isSendingOtp: Bool = false
        
        @Published private(set) var otpErrorMessage: String?
        
        @Published private(set) var resendErrorMessage: String?
        
        @Published private(set) var resetBtnEnabled: Bool = true
        
        // false until the server confirms a code was sent
        @Published private(set) var codeSent: Bool
        
        // the code that signed the person in ended the password from the
        // sign-up, so they set a new one (SdkAuthVerifyResult.passwordRetired)
        private(set) var passwordRetired = false
        
        // set after a rate limit; Resend stays disabled until it passes
        @Published private(set) var cooldown: SendCooldown?
        
        private let now: () -> Date
        
        private var cancellables = Set<AnyCancellable>()
        
        private let domain = "CreateNetworkVerifyViewModel"
        
        // `sendNotice` is the outcome of the send that led to this screen
        init(api: SdkApi?, userAuth: String, sendNotice: VerifySendNotice, now: @escaping () -> Date = Date.init) {
            self.api = api
            self.userAuth = userAuth
            self.now = now
            self.codeSent = sendNotice == .sent
            self.resendErrorMessage = sendNotice.errorMessage
            self.cooldown = SendCooldown.after(sendNotice, now: now())
            self.resetBtnEnabled = self.cooldown == nil
        }
        
        // Counts a rate limit down: refreshes the minutes left and re-enables
        // Resend once the retry time has passed. The view calls it every second.
        func tick() {
            guard let cooldown = cooldown else {
                return
            }
            if let notice = cooldown.notice(at: now()) {
                resendErrorMessage = notice.errorMessage
            } else {
                self.cooldown = nil
                resetBtnEnabled = true
                resendErrorMessage = nil
            }
        }
        
        func setOtpErrorMessage(_ message: String?) {
            otpErrorMessage = message
        }
        
        func setResendErrorMessage(_ message: String?) {
            resendErrorMessage = message
        }
        
        // nil when a send is already in progress
        func resendOtp() async -> VerifySendNotice? {
            
            if isSendingOtp {
                return nil
            }
            
            self.resendErrorMessage = nil
            self.isSendingOtp = true
            self.resetBtnEnabled = false

            let (notice, retryAfterSeconds): (VerifySendNotice, Int) = await withCheckedContinuation { [weak self] continuation in
                
                let callback = AuthVerifySendCallback { result, err in
                    
                    if let err = err {
                        print(err.localizedDescription)
                    }
                    
                    let transportError = err != nil || result == nil
                    continuation.resume(returning: (
                        err.map(VerifySendNotice.callFailed)
                            ?? VerifySendNotice.decide(transportError: transportError, sendError: result?.error),
                        transportError ? 0 : (result?.error?.retryAfterSeconds ?? 0)
                    ))
                    
                }
                
                guard let self = self, let api = self.api else {
                    continuation.resume(returning: (.sendFailed, 0))
                    return
                }

                api.authVerifySend(verifySendArgs(userAuth: self.userAuth), callback: callback)

            }
            
            self.isSendingOtp = false
            applyResendNotice(notice, retryAfterSeconds: retryAfterSeconds)
            
            return notice
                
        }
        
        func applyResendNotice(_ notice: VerifySendNotice, retryAfterSeconds: Int) {
            if notice == .sent {
                self.codeSent = true
                self.startResendButtonTimer()
                return
            }
            // a rate limit keeps Resend disabled until the retry time; any other
            // failure re-enables it so the user can retry
            self.cooldown = SendCooldown.after(notice, retryAfterSeconds: retryAfterSeconds, now: now())
            self.resetBtnEnabled = self.cooldown == nil
            self.resendErrorMessage = notice.errorMessage
        }
        
        
        private func startResendButtonTimer() {
            // the sdk's hold, the same on every app (SdkDefaultVerifyResendSettings)
            let delay = Int((SdkDefaultVerifyResendSettings()?.resendHoldMillis ?? 0) / 1000)
            Timer.publish(every: 1, on: .main, in: .common)
                .autoconnect()
                .scan(delay) { counter, _ in counter - 1 }
                .prefix(while: { $0 > 0 })
                .sink(receiveCompletion: { [weak self] _ in
                    self?.resetBtnEnabled = true
                }, receiveValue: { _ in })
                .store(in: &cancellables)
        }
        
        deinit {
            cancellables.removeAll()
        }
        
        /// The person left the step: they went back, or closed the window. The
        /// sdk sends the password from the sign-up with the code, so that it
        /// stays theirs on another network too, and holds it in memory for this
        /// step alone (sdk api_sign_up_password.go).
        func leave(drop: (SdkApi) -> Void = { $0.dropSignUpPassword() }) {
            if let api { drop(api) }
        }
        
        func submit(
            request: NetworkLoginRequest? = nil,
            send: ((SdkApi, SdkAuthVerifyArgs, SdkAuthVerifyCallbackProtocol) -> Void)? = nil
        ) async -> Result<String, Error> {
      
            if let request, !request.isCurrent { return .failure(CancellationError()) }
            if isSubmitting {
                return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "OTP is already being sent"]))
            }
            
            self.otpErrorMessage = nil
            self.isSubmitting = true

            do {

                let (result, passwordRetired): (String, Bool) = try await withCheckedThrowingContinuation { [weak self] continuation in

                    let callback = AuthVerifyCallback { result, err in
                        
                        if let err = err {
                            print(err.localizedDescription)
                            continuation.resume(throwing: err)
                            return
                        }
                        
                        guard let result = result else {
                            continuation.resume(throwing: NSError(domain: "CreateNetworkVerifyViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "verify result is nil"]))
                            return
                        }
                        
                        if let resultError = result.error {
                            if resultError.code == SdkSessionErrorCodeLimitReached {
                                // the account's cap of active sessions, not a
                                // wrong code
                                continuation.resume(throwing: SessionLimitReachedError())
                            } else if resultError.code == SdkTeamSsoRequiredErrorCode {
                                continuation.resume(throwing: TeamSignInRequiredError())
                            } else {
                                // the sdk's kind for the refusal, which the
                                // screen words itself (verifyFailureText)
                                continuation.resume(throwing: VerifyRefusedError(
                                    kind: SdkVerifyRefusalKindForError(nil, true, resultError.code, resultError.message)
                                ))
                            }

                            return
                        }

                        if let network = result.network {

                            if network.byJwt.isEmpty == false {
                                continuation.resume(returning: (network.byJwt, result.passwordRetired))
                            } else {
                                continuation.resume(throwing: NSError(domain: "CreateNetworkVerifyViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "byJWT is empty"]))
                            }

                        } else {
                            continuation.resume(throwing: NSError(domain: "CreateNetworkVerifyViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "network is nil"]))
                        }
                        
                    }
                    
                    guard let self = self, let api = request?.api ?? self.api else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let args = SdkAuthVerifyArgs()
                    args.verifyCode = self.otp
                    args.userAuth = self.userAuth

                    if let send { send(api, args, callback) }
                    else { api.authVerify(args, callback: callback) }

                }

                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isSubmitting = false
                self.passwordRetired = passwordRetired

                return .success(result)

            } catch {
                guard request?.isCurrent != false else { return .failure(CancellationError()) }
                self.isSubmitting = false
                
                return .failure(error)
            }
        }
    }
}

/// A refused verify code, as the sdk's kind (SdkVerifyRefusalKindForError).
struct VerifyRefusedError: Error {
    let kind: String
}

/// The line for a failed verify, on the verify step and for a sign-in added to
/// an account (AddedSignInVerifyModel), by the sdk's kind
/// (SdkVerifyRefusalKindForError, owner 2026-12-08): the account's cap of
/// active sessions, a Team's own sign-in, a refused code's translated line, and for a code that was
/// not checked why (monitor alert 202, the lines ur.io's verify screen uses):
/// too many tries (a 429), no answer, or a busy server (a 503); else the
/// generic line. Never the server's English, which every other sign-in step
/// shows when it has words. `error` is the call's error as the sdk handed it
/// over, which the sdk reads by its type.
func verifyFailureText(_ error: Error) -> String {
    if let message = SessionLimitReachedError.message(for: error) ?? TeamSignInRequiredError.message(for: error) {
        return message
    }
    let kind = (error as? VerifyRefusedError)?.kind
        ?? SdkVerifyRefusalKindForError(error, false, "", "")
    switch kind {
    case SdkVerifyRefusalKindCode:
        return String(localized: "There was a problem authenticating your verification code.")
    case SdkVerifyRefusalKindTooManyTries:
        return String(localized: "Too many tries. Please try again later.")
    case SdkVerifyRefusalKindUnreachable:
        return String(localized: "Could not connect. Check your internet connection and try again.")
    case SdkVerifyRefusalKindBusy:
        return String(localized: "The service is busy right now. Try again in a moment.")
    default:
        return String(localized: "Something went wrong. Please try again later.")
    }
}
