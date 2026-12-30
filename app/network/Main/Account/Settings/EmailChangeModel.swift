//
//  EmailChangeModel.swift
//  URnetwork
//
//  The verified email change of the Change email sheet (sdk
//  api_email_change.go): the new address, then the code sent to the current
//  email and the one sent to the new address, and the change completes once
//  both are confirmed. The password stays the same. The sdk checks the
//  address and normalizes the codes; this model holds the sheet's step and
//  words each refusal by its code (AuthEmailChangeErrorCode*), falling back
//  to the server's message for a code this app does not know.
//
//  The routes need the network credential: without it the sdk fails the
//  request before sending it, which reads as "Sign in again", as owner_only
//  does.
//

import Foundation
import URnetworkSdk

@MainActor
final class EmailChangeModel: ObservableObject {

    enum Step: Equatable {
        /// the new address
        case enterEmail
        /// the codes sent to the current email (masked by the server) and
        /// to the new one
        case enterCodes(currentEmail: String, newEmail: String)
        /// the account's email sign-in is `email` now
        case done(email: String, otherSessionsSignedOut: Bool)
    }

    @Published private(set) var step: Step = .enterEmail

    @Published var newEmail: String = "" {
        didSet {
            errorMessage = nil
        }
    }
    @Published var currentCode: String = "" {
        didSet {
            errorMessage = nil
        }
    }
    @Published var newCode: String = "" {
        didSet {
            errorMessage = nil
        }
    }
    /// the code sent to that address was accepted: its field is done
    @Published private(set) var currentConfirmed = false
    @Published private(set) var newConfirmed = false

    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?

    /// The next request waits a few seconds after one without an answer: it may
    /// still run, and a new request for codes stops the first ones.
    @Published private(set) var isHeld = false

    /// a request for codes got no answer: a change may wait for them
    private var mayWait = false
    /// a confirmation got no answer: the email may be changed
    private var mayBeChanged = false
    /// the sheet closed: a request that still runs says what waits
    private var isClosed = false

    private static let holdMillis: Int64 = 5_000

    private let api: UrApiServiceProtocol

    init(api: UrApiServiceProtocol) {
        self.api = api
    }

    var isDone: Bool {
        if case .done = step {
            return true
        }
        return false
    }

    var canSendCodes: Bool {
        !isBusy && !isHeld && !newEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// every code not yet accepted is entered
    var canConfirm: Bool {
        !isBusy && !isHeld
            && (currentConfirmed || !currentCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (newConfirmed || !newCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Asks for the change: a code to the current email and one to the new
    /// address. The address is checked here first (ValidateEmailChangeAddress).
    func sendCodes() async {
        let email = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSendCodes else {
            return
        }
        if !SdkValidateEmailChangeAddress(email).isEmpty {
            errorMessage = Self.text(code: SdkAuthEmailChangeErrorCodeInvalidEmail, message: "")
            return
        }
        isClosed = false
        isBusy = true
        errorMessage = nil
        let change = await api.authEmailChange(newEmail: email)
        isBusy = false
        holdIfUnknown(change?.outcome, retryAfterMillis: change?.retryAfterMillis)
        if isClosed {
            // the codes are sent, or may be, for a sheet that is gone
            if change?.outcome == SdkRecheckOutcomeUnknown
                || (change?.outcome == SdkRecheckOutcomeDone && change?.result?.error == nil) {
                mayWait = true
            }
            cancelIfWaiting()
            return
        }
        if change?.outcome == SdkRecheckOutcomeUnknown {
            mayWait = true
            errorMessage = String(localized: "We couldn't confirm the codes were sent. Check your inbox, and wait a moment before asking again: a new request makes the first codes stop working.")
            return
        }
        if let error = change?.result?.error {
            errorMessage = Self.text(code: error.code, message: error.message)
            return
        }
        guard change?.outcome == SdkRecheckOutcomeDone, let result = change?.result else {
            errorMessage = Self.failedText(kind: change?.errorKind)
            return
        }
        mayWait = false
        mayBeChanged = false
        currentCode = ""
        newCode = ""
        currentConfirmed = false
        newConfirmed = false
        step = .enterCodes(currentEmail: result.currentEmail, newEmail: result.newEmail)
    }

    /// Confirms with the codes not yet accepted. True once the change is
    /// complete, for a sheet that closed meanwhile too.
    func confirm() async -> Bool {
        guard case .enterCodes(_, let newEmail) = step, canConfirm else {
            return false
        }
        isClosed = false
        isBusy = true
        errorMessage = nil
        let isChanged = await confirmed(newEmail: newEmail)
        isBusy = false
        // a confirmation that may still run is left alone: its change is made,
        // or its codes expire
        if isClosed, !isChanged, errorMessage != Self.unconfirmedText {
            cancelIfWaiting()
        }
        return isChanged
    }

    private func confirmed(newEmail: String) async -> Bool {
        let change = await api.authEmailChangeConfirm(
            currentCode: currentConfirmed ? "" : currentCode,
            newCode: newConfirmed ? "" : newCode,
            newEmail: newEmail
        )
        holdIfUnknown(change?.outcome, retryAfterMillis: change?.retryAfterMillis)
        if change?.outcome == SdkRecheckOutcomeUnknown {
            mayBeChanged = true
            errorMessage = Self.unconfirmedText
            return false
        }
        guard let result = change?.result else {
            errorMessage = Self.failedText(kind: change?.errorKind)
            return false
        }
        if let error = result.error {
            if error.code == SdkAuthEmailChangeErrorCodeNoChange, change?.errorKind.isEmpty == true, mayBeChanged {
                // the server says the same of a change that the confirmation
                // without an answer made: the account's email tells which it is
                let email = try? await api.networkUser().emailSignIn()
                guard let email else {
                    errorMessage = Self.unconfirmedText
                    return false
                }
                if email.caseInsensitiveCompare(newEmail) == .orderedSame {
                    step = .done(email: email, otherSessionsSignedOut: false)
                    return true
                }
            }
            if error.endsRequest() {
                // nothing waits any more (expired, too many wrong codes, or
                // the address was taken): the change starts again
                step = .enterEmail
            } else if error.code == SdkAuthEmailChangeErrorCodeCodeInvalid {
                // a wrong code keeps the fields; a code accepted is done
                currentConfirmed = !result.needsCurrentCode()
                newConfirmed = !result.needsNewCode()
            }
            errorMessage = Self.text(code: error.code, message: error.message)
            return false
        }
        if result.complete {
            step = .done(email: result.email, otherSessionsSignedOut: result.otherSessionsSignedOut)
            return true
        }
        // one code accepted, the other still to enter
        currentConfirmed = !result.needsCurrentCode()
        newConfirmed = !result.needsNewCode()
        if change?.errorKind.isEmpty == false {
            // the answer was lost, and the change still waits
            errorMessage = String(localized: "Your email isn't changed yet. Try again: a code that wasn't used still works.")
        }
        return false
    }

    private func holdIfUnknown(_ outcome: String?, retryAfterMillis: Int64?) {
        guard outcome == SdkRecheckOutcomeUnknown else {
            return
        }
        let millis = max(Self.holdMillis, retryAfterMillis ?? 0)
        isHeld = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(millis) * 1_000_000)
            self?.isHeld = false
        }
    }

    /// The sheet closed while the codes were waiting, or may have been: the
    /// change ends, fire and forget, so its codes stop working. A request that
    /// still runs isn't cut short: once its answer is there, it ends the change
    /// that waits, or says that the email is changed.
    func cancelIfWaiting() {
        isClosed = true
        guard !isBusy else {
            return
        }
        if case .enterCodes = step {
            step = .enterEmail
        } else if !mayWait {
            return
        }
        mayWait = false
        let api = api
        Task {
            _ = await api.authEmailChangeCancel()
        }
    }

    /// A request that changed nothing, by the sdk's kind of its failure:
    /// without the network credential it was never sent.
    private static func failedText(kind: String?) -> String {
        if kind == SdkApiErrorKindNotSent {
            return text(code: SdkAuthEmailChangeErrorCodeOwnerOnly, message: "")
        }
        return ApiFailure(kind: kind ?? "").text(failed: genericText)
    }

    private static var unconfirmedText: String {
        String(localized: "We couldn't confirm the change yet. Wait a moment, then try again: a code that wasn't used still works.")
    }

    static var genericText: String {
        String(localized: "Something went wrong. Please try again later.")
    }

    /// The words for a refusal's code; the server's message for a code this
    /// app does not know.
    static func text(code: String, message: String) -> String {
        switch code {
        case SdkAuthEmailChangeErrorCodeOwnerOnly:
            return String(localized: "Sign in again to change your email.")
        case SdkAuthEmailChangeErrorCodeNoEmail:
            return String(localized: "Your account has no email sign-in. Add one as a sign-in method instead.")
        case SdkAuthEmailChangeErrorCodeEmailUnverified:
            return String(localized: "Verify your current email before you change it.")
        case SdkAuthEmailChangeErrorCodeInvalidEmail:
            return String(localized: "Enter a valid email address.")
        case SdkAuthEmailChangeErrorCodeSameEmail:
            return String(localized: "That's already your email.")
        case SdkAuthEmailChangeErrorCodeEmailInUse:
            return String(localized: "Another account already uses that email.")
        case SdkAuthEmailChangeErrorCodeRateLimited:
            return String(localized: "Too many tries. Please try again later.")
        case SdkAuthEmailChangeErrorCodeSendFailed:
            return String(localized: "The code could not be sent. Please try again.")
        case SdkAuthEmailChangeErrorCodeNoChange:
            return String(localized: "This email change ended before it was confirmed. Start again.")
        case SdkAuthEmailChangeErrorCodeCodeInvalid:
            return String(localized: "That code is wrong. Check it and try again.")
        case SdkAuthEmailChangeErrorCodeTooManyTries:
            return String(localized: "Too many wrong codes. Start again.")
        default:
            return message.isEmpty ? genericText : message
        }
    }
}
