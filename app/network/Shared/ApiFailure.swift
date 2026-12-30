//
//  ApiFailure.swift
//  URnetwork
//
//  An api call's failure, as the sdk classifies it (SdkApiErrorKindFor and
//  SdkApiErrorRetryAfterMillisFor; owner 2026-12-14: an app reads a failure
//  only through the sdk's ApiErrorKindFor, never by its text, the same on
//  android, windows, linux and ur.io). A keyed call (a POST with an
//  idempotency key) that ends without a definitive answer may or may not have
//  taken effect, so a screen re-checks the state before it says anything
//  failed, and says it couldn't confirm when the state can't tell. A screen
//  never shows Go's or the server's text for a failed call (owner
//  2026-12-15, decision 5), and never words an unknown outcome as a plain
//  failure that invites a blind retry.
//
//  The classifier reads the Go error the sdk handed over: gomobile gives it
//  to Swift as an NSError that holds the Go error, and taking that NSError
//  back reads the Go error again. So a call site passes the callback's `err`
//  as it was received (rethrowing it is fine); an error rebuilt from its
//  text reads as failed.
//

import Foundation
import URnetworkSdk

/// An api call's failure: its kind, one of SdkApiErrorKind*, and the
/// server's wait.
struct ApiFailure: Equatable {

    /// one of SdkApiErrorKind*
    let kind: String
    /// milliseconds the server asked to wait before a new attempt
    /// (Retry-After), 0 for none
    var retryAfterMillis: Int64 = 0

    /// The failure of an api call's error, as the sdk handed it over; nil
    /// for no error.
    static func of(_ err: Error?) -> ApiFailure? {
        guard let err else {
            return nil
        }
        let kind = SdkApiErrorKindFor(err)
        return ApiFailure(
            kind: kind.isEmpty ? SdkApiErrorKindFailed : kind,
            retryAfterMillis: SdkApiErrorRetryAfterMillisFor(err)
        )
    }

    /// A failure without a call error to read: an answer without what the
    /// screen needs, or a refusal without words.
    static let failed = ApiFailure(kind: SdkApiErrorKindFailed)

    /// Whether `code` is one of the sdk's kinds of a failed call
    /// (SdkApiErrorKind*), which no refusal code of the server shares. A
    /// state that carries a failed call as its code (the crypto invoice's
    /// errorCode) holds one of these, and the call's own text beside it,
    /// which is never shown.
    static func isKind(_ code: String) -> Bool {
        [
            SdkApiErrorKindOutcomeUnknown,
            SdkApiErrorKindInProgress,
            SdkApiErrorKindNotSent,
            SdkApiErrorKindRetryShortly,
            SdkApiErrorKindFailed,
        ].contains(code)
    }

    /// the call may or may not have taken effect: re-check before saying it
    /// failed
    var outcomeUnknown: Bool {
        kind == SdkApiErrorKindOutcomeUnknown || kind == SdkApiErrorKindInProgress
    }

    /// the same, while its first copy may still be running: wait before a
    /// new attempt
    var inProgress: Bool {
        kind == SdkApiErrorKindInProgress
    }

    /// refused before anything was sent, for want of the network credential:
    /// nothing ran, and every retry fails the same way until the person signs
    /// in again
    var notSent: Bool {
        kind == SdkApiErrorKindNotSent
    }

    /// the server could not take it now: nothing ran; wait, then a new
    /// attempt
    var retryShortly: Bool {
        kind == SdkApiErrorKindRetryShortly
    }

    /// How long a screen waits with a new attempt, in milliseconds: a few
    /// seconds while a first copy may still run or the server is busy, and at
    /// least what the server asked for; 0 for none.
    var holdMillis: Int64 {
        if inProgress {
            return max(retryAfterMillis, 5_000)
        }
        if retryShortly {
            return max(retryAfterMillis, 3_000)
        }
        return 0
    }

    /// The line a screen shows for a failure that has one of its own on every
    /// screen: busy for retry_shortly, sign in again for not_sent; nil for
    /// the other kinds, which the screen words.
    var commonLine: String? {
        if retryShortly {
            return String(localized: "The service is busy right now. Try again in a moment.")
        }
        if notSent {
            return String(localized: "Sign in again, then try once more.")
        }
        return nil
    }

    /**
     * The line for a call that failed with this failure: `outcomeUnknown`
     * when the call may have taken effect (nil when the screen has no line
     * of its own for that, so `failed` shows), the common line for busy and
     * sign in again, else the screen's `failed` line.
     */
    func text(failed: String, outcomeUnknown outcomeUnknownLine: String? = nil) -> String {
        if outcomeUnknown, let outcomeUnknownLine {
            return outcomeUnknownLine
        }
        return commonLine ?? failed
    }
}

/// A refusal the server answered (a result's error), with its message. A
/// screen shows the message only when a person can read it
/// (signInRefusalText), else its own line.
struct ApiRefusedError: Error, Equatable {
    let message: String
}

/**
 * A screen's line for a call that failed with `error`: a refusal the server
 * worded in its words (ApiRefusedError, SignInRefusedError), any other
 * failure by the sdk's kind of the call's error (ApiFailure.text): never the
 * error's own text. `failed` is the screen's line for the action;
 * `outcomeUnknown` its line for a call that may have taken effect.
 */
func apiFailureText(_ error: Error, failed: String, outcomeUnknown: String? = nil) -> String {
    if let refused = error as? ApiRefusedError {
        return signInRefusalText(refused.message) ?? failed
    }
    if let refused = error as? SignInRefusedError {
        return signInRefusalText(refused.message) ?? failed
    }
    return (ApiFailure.of(error) ?? ApiFailure.failed).text(failed: failed, outcomeUnknown: outcomeUnknown)
}

/// How long a keyed call runs before its screen says "Still working…"
/// (owner decision 8): the sdk's deadline (a minute) is the call's only
/// cut-off, and no app timer ends it.
enum ApiStillWorking {

    static let afterSeconds: UInt64 = 10

    static var text: String {
        String(localized: "Still working…")
    }
}
