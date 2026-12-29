//
//  ApiBrowserSignIn.swift
//  URnetwork
//
//  Sign in with Microsoft and Sign in with X, for the login screen and the
//  add sign-in method sheet. The flow is the sdk's browser sign-in
//  (MicrosoftSignInAttempt and XSignInAttempt, sdk oauth_browser_sign_in.go),
//  and no app carries either provider's client: the app opens the attempt's
//  start url, the api sends the browser on to the provider with its own
//  client, and the api's callback returns to urnetwork://oauth/<provider>
//  with an identity token or an error. Finishing the attempt with that url
//  checks its state and the token's nonce. X issues no identity token, so
//  the api hands back one it signed for the X account (sdk oauth_x.go).
//
//  iOS and the macOS App Store build run the browser in an
//  ASWebAuthenticationSession, which takes the return itself. The
//  direct-download build opens the default browser, as its Google and Apple
//  browser flow does (BrowserSso): NetworkApp.onOpenURL routes the return
//  through the DeepLinkRouter to the screen whose attempt waits for it
//  (ApiBrowserSignInAttempts), and an attempt nobody returns to ends after
//  BrowserSso.attemptTimeout.
//
//  The stack shows these providers from the sdk's default list, without
//  asking the api (SsoSignInStack), so not_configured is the answer of an api
//  that cannot complete a provider whose button shows.
//
//  A return carries an identity token, so return urls are never logged.
//

import Foundation
import AuthenticationServices
import URnetworkSdk

/// A provider that signs in through the browser with the api's client. The
/// raw value names its return, urnetwork://oauth/<provider>.
enum ApiBrowserSignInProvider: String, CaseIterable, Equatable {
    case microsoft
    case x

    /// The provider's button in the single sign-on stack.
    var ssoProvider: SsoProvider {
        switch self {
        case .microsoft:
            return .microsoft
        case .x:
            return .x
        }
    }

    /// The auth_jwt_type of the provider's identity token, for /auth/login,
    /// /auth/add-auth and /auth/network-create.
    var authJwtType: String {
        switch self {
        case .microsoft:
            return SdkAuthJwtTypeMicrosoft
        case .x:
            return SdkAuthJwtTypeX
        }
    }
}

enum ApiBrowserSignIn {

    /// The platform claim of an attempt's state; the api returns to the
    /// urnetwork scheme for both.
    static var platform: String {
        #if os(iOS)
        return SdkOAuthPlatformIos
        #else
        return SdkOAuthPlatformMacos
        #endif
    }

    /// How an attempt ended, as the screens show it.
    enum Outcome: Equatable {
        /// the identity token, for /auth/login or /auth/add-auth
        case signedIn(idToken: String)
        /// the person backed out: nothing is shown
        case cancelled
        /// a return for another attempt (a stray or replayed one): ignored,
        /// and the attempt in flight keeps waiting
        case notThisAttempt
        /// what the screen shows
        case failed(String)
    }

    /// The end of an attempt the direct-download build routed a return to,
    /// with its provider.
    struct Finished: Equatable {
        let provider: ApiBrowserSignInProvider
        let outcome: Outcome
    }

    static func failedText(_ provider: ApiBrowserSignInProvider) -> String {
        switch provider {
        case .microsoft:
            return String(localized: "Error signing in with Microsoft")
        case .x:
            return String(localized: "Error signing in with X")
        }
    }

    /// The api has no sign-in configured for the provider (not_configured).
    static func notConfiguredText(_ provider: ApiBrowserSignInProvider) -> String {
        switch provider {
        case .microsoft:
            return String(localized: "Sign in with Microsoft isn't available yet. Try another way to sign in.")
        case .x:
            return String(localized: "Sign in with X isn't available yet. Try another way to sign in.")
        }
    }

    /// Whether a url the app was opened with is a Microsoft or X sign-in
    /// return, of any attempt.
    static func isReturnUrl(_ url: URL) -> Bool {
        let returnUrl = url.absoluteString
        return SdkIsMicrosoftSignInReturnUrl(returnUrl) || SdkIsXSignInReturnUrl(returnUrl)
    }

    /// A new attempt for this platform, nil when the sdk could not make one.
    static func newAttempt(_ provider: ApiBrowserSignInProvider) -> ApiBrowserSignInAttempt? {
        ApiBrowserSignInAttempt(provider, platform: platform)
    }

    /// Finishes `attempt` with the url the browser returned.
    static func finish(_ attempt: ApiBrowserSignInAttempt, returnUrl: URL) -> Outcome {
        do {
            let idToken = try attempt.finish(returnUrl.absoluteString)
            return .signedIn(idToken: idToken)
        } catch {
            return outcome(error, provider: attempt.provider)
        }
    }

    /// The outcome of a return the attempt could not use, by the code its
    /// message starts with (sdk BrowserSignInErrorCodeOf).
    static func outcome(_ error: Error, provider: ApiBrowserSignInProvider) -> Outcome {
        let message = error.localizedDescription
        switch SdkBrowserSignInErrorCodeOf(message) {
        case SdkBrowserSignInErrorCodeNotThisAttempt:
            print("[\(provider.rawValue)] ignored a return that is not this attempt's")
            return .notThisAttempt
        case SdkBrowserSignInErrorCodeCancelled:
            return .cancelled
        case SdkBrowserSignInErrorCodeNotConfigured:
            return .failed(notConfiguredText(provider))
        case SdkBrowserSignInErrorCodeExpired:
            // as the direct-download build's own timeout says it
            return .failed(BrowserSso.Failure.expired.userMessage)
        default:
            // the code alone: the message can be the provider's own text
            print("[\(provider.rawValue)] sign-in failed: \(SdkBrowserSignInErrorCodeOf(message))")
            // a refusal by the server or the provider in its own words (X: an
            // account without a confirmed email), the app's line without them
            // (SignInRefusal.swift)
            let refusal = SdkBrowserSignInRefusalText(message)
            return .failed(refusal.isEmpty ? failedText(provider) : refusal)
        }
    }

    /// One attempt in an authentication session over `anchor` (iOS and the
    /// macOS App Store build): the session opens the attempt's start url on
    /// `apiUrl` and hands the return back itself. The session ends with that
    /// return, so a return for another attempt ends this one too, showing
    /// nothing. Cancelling the task closes the session's page, as its own
    /// Cancel does.
    @MainActor
    static func signInInSession(_ provider: ApiBrowserSignInProvider, apiUrl: String, anchor: ASPresentationAnchor) async -> Outcome {
        guard let attempt = newAttempt(provider),
              let startUrl = URL(string: attempt.startUrl(apiUrl)) else {
            return .failed(failedText(provider))
        }
        let session = ApiBrowserSignInSession(anchor: anchor)
        switch await session.run(startUrl, callbackScheme: attempt.returnScheme) {
        case .returned(let returnUrl):
            return finish(attempt, returnUrl: returnUrl)
        case .cancelled:
            return .cancelled
        case .failed:
            return .failed(failedText(provider))
        }
    }
}

/// One attempt of a provider: the sdk's attempt for it. Microsoft's and X's
/// have the same shape (state, nonce, start url, return scheme, finish). Its
/// values never change after it is made.
final class ApiBrowserSignInAttempt {

    private enum SdkAttempt {
        case microsoft(SdkMicrosoftSignInAttempt)
        case x(SdkXSignInAttempt)
    }

    let provider: ApiBrowserSignInProvider
    private let sdkAttempt: SdkAttempt

    /// A new attempt for `platform`, one of the sdk's OAuthPlatform values;
    /// nil when the sdk could not make one.
    init?(_ provider: ApiBrowserSignInProvider, platform: String) {
        var error: NSError?
        switch provider {
        case .microsoft:
            guard let attempt = SdkNewMicrosoftSignInAttempt(platform, &error), error == nil else {
                print("[microsoft] could not start an attempt: \(error?.localizedDescription ?? "")")
                return nil
            }
            sdkAttempt = .microsoft(attempt)
        case .x:
            guard let attempt = SdkNewXSignInAttempt(platform, &error), error == nil else {
                print("[x] could not start an attempt: \(error?.localizedDescription ?? "")")
                return nil
            }
            sdkAttempt = .x(attempt)
        }
        self.provider = provider
    }

    /// The url the browser opens: the api's start endpoint with the
    /// attempt's state and nonce. "" without an api url.
    func startUrl(_ apiUrl: String) -> String {
        switch sdkAttempt {
        case .microsoft(let attempt):
            return attempt.startUrl(apiUrl)
        case .x(let attempt):
            return attempt.startUrl(apiUrl)
        }
    }

    /// The scheme the attempt returns to, which ends its authentication
    /// session.
    var returnScheme: String {
        switch sdkAttempt {
        case .microsoft(let attempt):
            return attempt.getReturnScheme()
        case .x(let attempt):
            return attempt.getReturnScheme()
        }
    }

    /// The identity token of a usable return. Otherwise throws the sdk's
    /// error, whose message starts with a BrowserSignInErrorCode.
    func finish(_ returnUrl: String) throws -> String {
        switch sdkAttempt {
        case .microsoft(let attempt):
            return try attempt.finish(returnUrl).idToken
        case .x(let attempt):
            return try attempt.finish(returnUrl).idToken
        }
    }
}

/// One authentication session and the window it presents over. The session
/// holds its presentation provider weakly, so this object holds the session
/// and the session's completion holds this object, until the session ends.
@MainActor
private final class ApiBrowserSignInSession: NSObject, ASWebAuthenticationPresentationContextProviding {

    enum End {
        case returned(URL)
        case cancelled
        case failed
    }

    private let anchor: ASPresentationAnchor
    private var session: ASWebAuthenticationSession?
    private var continuation: CheckedContinuation<End, Never>?

    init(anchor: ASPresentationAnchor) {
        self.anchor = anchor
    }

    func run(_ url: URL, callbackScheme: String) async -> End {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    // cancelled before the page opened
                    continuation.resume(returning: .cancelled)
                    return
                }
                self.continuation = continuation
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { returnUrl, error in
                    let end = ApiBrowserSignInSession.end(returnUrl: returnUrl, error: error)
                    Task { @MainActor in
                        self.finish(end)
                    }
                }
                session.presentationContextProvider = self
                self.session = session
                if !session.start() {
                    print("[sso] the authentication session did not start")
                    finish(.failed)
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.cancel()
            }
        }
    }

    /// The caller's task was cancelled: the page closes. The session may still
    /// call its completion, which finds the attempt ended.
    private func cancel() {
        session?.cancel()
        finish(.cancelled)
    }

    /// Resumes the caller once, and lets the session go.
    private func finish(_ end: End) {
        session = nil
        guard let continuation else {
            return
        }
        self.continuation = nil
        continuation.resume(returning: end)
    }

    nonisolated private static func end(returnUrl: URL?, error: Error?) -> End {
        if let returnUrl {
            return .returned(returnUrl)
        }
        if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
            return .cancelled
        }
        print("[sso] the authentication session ended without a return: \(error?.localizedDescription ?? "")")
        return .failed
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor
    }
}

/// The direct-download build's Microsoft or X attempt in flight: one at a
/// time, with a fresh state and nonce each time, replacing any before it. Its
/// start url opens in the default browser, and the screen that started it
/// hands it the return the DeepLinkRouter holds. It ends on its own return,
/// on cancel, or after BrowserSso.attemptTimeout, as the Google and Apple
/// browser attempts do.
@MainActor
final class ApiBrowserSignInAttempts {

    private var attempt: ApiBrowserSignInAttempt?
    private var timeoutTask: Task<Void, Never>?

    /// an attempt waits for its return
    var isPending: Bool {
        attempt != nil
    }

    /// Starts an attempt of `provider` and returns the url to open, nil when
    /// none could be made. `onTimeout` runs if no return ended the attempt
    /// first.
    func begin(_ provider: ApiBrowserSignInProvider, apiUrl: String, onTimeout: @escaping @MainActor () -> Void) -> URL? {
        cancel()
        guard let attempt = ApiBrowserSignIn.newAttempt(provider),
              let url = URL(string: attempt.startUrl(apiUrl)) else {
            return nil
        }
        self.attempt = attempt
        let timeout = BrowserSso.attemptTimeout
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let self, self.attempt === attempt else {
                return
            }
            self.cancel()
            onTimeout()
        }
        return url
    }

    /// The end of a return: nil with no attempt waiting, or for another
    /// attempt's return (another provider's included), which leaves this one
    /// waiting. Any other outcome ends the attempt.
    func finish(_ returnUrl: URL) -> ApiBrowserSignIn.Finished? {
        guard let attempt else {
            return nil
        }
        let outcome = ApiBrowserSignIn.finish(attempt, returnUrl: returnUrl)
        if outcome == .notThisAttempt {
            return nil
        }
        cancel()
        return ApiBrowserSignIn.Finished(provider: attempt.provider, outcome: outcome)
    }

    func cancel() {
        timeoutTask?.cancel()
        timeoutTask = nil
        attempt = nil
    }
}
