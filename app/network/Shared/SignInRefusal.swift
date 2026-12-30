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

import AuthenticationServices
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
        guard error is SignInRefusedError else {
            return nil
        }
        return signInErrorWords(for: error)
    }
}

/// The server's words for a failed sign-in call, by the sdk's one rule on
/// every app and every path (SignInErrorText; owner 2026-12-08): a refusal's
/// sentence (SignInRefusedError, a network create's refusal). nil for a
/// refusal without one, and for a call that failed (offline, a timeout, a
/// refusal by HTTP status), whose words are Go's and are never shown.
func signInErrorWords(for error: Error) -> String? {
    let words: String
    if let refused = error as? SignInRefusedError {
        words = SdkSignInErrorText("", refused.message)
    } else if case NetworkCreateError.refused(let message) = error {
        words = SdkSignInErrorText("", message)
    } else {
        words = SdkSignInErrorText(error.localizedDescription, "")
    }
    return words.isEmpty ? nil : words
}

/// The line for a failed sign-in call by the sdk's kind of its error
/// (SdkSignInFailureKindForError), whose text is never shown: too many tries
/// for the api's attempt limit or the edge's own (a 429), could not connect
/// for no answer, busy for a 503; nil for any other failure, which keeps the
/// screen's own line. The api's attempt limit read as the generic line, so a
/// person tried again on every device and each try was refused and counted
/// again (support inbox 10236). No line tells whether an account exists.
/// `error` is the call's error as the sdk handed it over.
func signInCallFailureText(for error: Error) -> String? {
    switch SdkSignInFailureKindForError(error) {
    case SdkSignInFailureKindTooManyTries:
        return String(localized: "Too many tries. Please try again later.")
    case SdkSignInFailureKindUnreachable:
        return String(localized: "Could not connect. Check your internet connection and try again.")
    case SdkSignInFailureKindBusy:
        return String(localized: "The service is busy right now. Try again in a moment.")
    default:
        return nil
    }
}

/// A sign-in screen's line for a failed sign-in, on every path (password,
/// code, recovery phrase, create network, verify, single sign-on):
/// `failureMessage` (a wallet's words for a signature from another account),
/// a Team that takes its own provider's sign-in alone, the account's cap of
/// active sessions, the server's words for a refusal it worded
/// (signInErrorWords), the line for a failed call's kind
/// (signInCallFailureText), else the screen's `generic` line.
func signInFailureText(
    _ error: Error,
    failureMessage: String? = nil,
    generic: String = String(localized: "There was an error logging in")
) -> String {
    failureMessage
        ?? TeamSignInRequiredError.message(for: error)
        ?? SessionLimitReachedError.message(for: error)
        ?? signInErrorWords(for: error)
        ?? signInCallFailureText(for: error)
        ?? generic
}

/// The line for an account that is there while this device couldn't sign in to
/// it (DeviceManager.authenticateNetworkClient). To make a new account again
/// would be refused, so its line says to sign in, unless `triesAgain`: the next
/// try is the same sign-in.
func deviceSignInFailureText(_ error: Error, newNetwork: Bool, triesAgain: Bool = false) -> String {
    if let message = SessionLimitReachedError.message(for: error) {
        return message
    }
    if newNetwork {
        return triesAgain
            ? String(localized: "Your account was created, but this device couldn't finish signing in. Try again.")
            : String(localized: "Your account may already have been created. Sign in to continue.")
    }
    if ApiFailure.of(error)?.outcomeUnknown == true {
        return String(localized: "We couldn't confirm this device was signed in. Try again.")
    }
    return String(localized: "There was an error logging in")
}

/// The add sign-in method sheet's line for a failed AddAuth: the server's
/// words for a refusal it worded, `generic` for a refusal without them; a
/// wallet signature from another account, and Apple's own sign-in failure,
/// keep their words; and a request that failed is worded by the sdk's kind
/// of its error, never its own text (owner 2026-12-15, decision 5).
func addAuthFailureText(_ error: Error, generic: String) -> String {
    if error is SignInRefusedError {
        return SignInRefusedError.text(for: error) ?? generic
    }
    if error is WalletSignatureMismatchError || (error as NSError).domain == ASAuthorizationError.errorDomain {
        return error.localizedDescription
    }
    return apiFailureText(
        error,
        failed: String(localized: "We couldn't add the sign-in method. Try again."),
        outcomeUnknown: String(localized: "We couldn't confirm the change to your sign-in methods. Check the list before trying again.")
    )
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
