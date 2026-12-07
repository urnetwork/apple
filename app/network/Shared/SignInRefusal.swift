//
//  SignInRefusal.swift
//  URnetwork
//
//  The words a screen shows for a refused sign-in, on every provider. The api
//  says why it refused in a sentence: an AuthLoginResult, AddAuthResult or
//  NetworkCreateResult error message, or the error of a Google, Apple,
//  Microsoft or X browser return, such as X's refusal of an account without a
//  confirmed email, which says what to do. A screen shows those words, and its
//  own generic line only when the server sent none a person can read: an
//  empty message, or a bare protocol code such as invalid_request (sdk
//  SignInRefusalText; owner 2026-12-06, Question 90). The refusals with a code
//  of their own keep their lines: the account's cap of active sessions
//  (SessionLimitReachedError) and a wallet signature from another account
//  (WalletSignatureMismatchError).
//

import Foundation
import URnetworkSdk

/// The server's words in a refusal's message, nil when it sent none a person
/// can read (sdk SignInRefusalText).
func signInRefusalText(_ message: String) -> String? {
    let text = SdkSignInRefusalText(message)
    return text.isEmpty ? nil : text
}

extension SignInRefusedError {
    /// The server's words when `error` is a refusal it worded; nil for a
    /// refusal without readable words and for any other error.
    static func text(for error: Error) -> String? {
        guard let refused = error as? SignInRefusedError else {
            return nil
        }
        return signInRefusalText(refused.message)
    }
}

/// The sign-in screen's line for a failed sign-in: `failureMessage` (a
/// wallet's words for a signature from another account), the account's cap
/// of active sessions, the server's words for a refusal it worded, else the
/// generic line.
func signInFailureText(_ error: Error, failureMessage: String? = nil) -> String {
    failureMessage
        ?? SessionLimitReachedError.message(for: error)
        ?? SignInRefusedError.text(for: error)
        ?? String(localized: "There was an error logging in")
}

/// The add sign-in method sheet's line for a failed AddAuth: the server's
/// words for a refusal it worded, `generic` for a refusal without them, and
/// the error's own description for anything else (a wallet signature from
/// another account, a request that failed).
func addAuthFailureText(_ error: Error, generic: String) -> String {
    guard error is SignInRefusedError else {
        return error.localizedDescription
    }
    return SignInRefusedError.text(for: error) ?? generic
}

extension BrowserSso.Failure {
    /// What the user sees when a Google or Apple browser attempt failed
    /// (never for a stray return): a refusal by the provider or the server in
    /// its own words when it sent readable ones.
    var userMessage: String {
        switch self {
        case .provider(let message):
            return signInRefusalText(message) ?? String(localized: "There was an error logging in")
        case .expired:
            return String(localized: "Sign-in timed out. Please try again.")
        case .noAttempt, .unexpectedReturn, .providerMismatch, .noToken, .nonceMismatch:
            return String(localized: "There was an error logging in")
        }
    }
}
