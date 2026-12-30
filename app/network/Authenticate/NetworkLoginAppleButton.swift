//
//  NetworkLoginAppleButton.swift
//  URnetwork
//
//  Sign in with Apple's native request in the single sign-on stack's look
//  (SsoSignInButton), for iOS and the macOS App Store build; the
//  direct-download build signs in with Apple through the browser
//  (BrowserSso). SignInWithAppleButton cannot take that look, so the shared
//  button runs the request SignInWithAppleButton ran: on the tap, a new Apple
//  ID request, configured by the caller (the login attempt's state and the
//  email scope), performed through ASAuthorizationController, whose result
//  goes to the caller's completion.
//

import AuthenticationServices
import SwiftUI

/// The login screen's Sign in with Apple. One NetworkLoginAppleAttempt per
/// invocation; once its completion is taken the button is replaced, so a
/// retry starts a new one.
struct NetworkLoginAppleButton: View {
    let begin: () -> NetworkLoginRequest?
    let complete: @MainActor (Result<ASAuthorization, Error>, NetworkLoginRequest) async -> Void
    let enabled: Bool
    let isProcessing: Bool
    @State private var attemptId = UUID()

    init(
        begin: @escaping () -> NetworkLoginRequest?,
        complete: @escaping @MainActor (Result<ASAuthorization, Error>, NetworkLoginRequest) async -> Void,
        enabled: Bool = true,
        isProcessing: Bool = false
    ) {
        self.begin = begin
        self.complete = complete
        self.enabled = enabled
        self.isProcessing = isProcessing
    }

    var body: some View {
        NetworkLoginAppleAttemptButton(
            begin: begin,
            complete: complete,
            enabled: enabled,
            isProcessing: isProcessing,
            finished: { attemptId = UUID() }
        )
        .id(attemptId)
    }
}

private struct NetworkLoginAppleAttemptButton: View {
    let begin: () -> NetworkLoginRequest?
    let complete: @MainActor (Result<ASAuthorization, Error>, NetworkLoginRequest) async -> Void
    let enabled: Bool
    let isProcessing: Bool
    let finished: () -> Void
    @StateObject private var attempt = NetworkLoginAppleAttempt()

    var body: some View {
        // Capture this invocation's object in both closures. Replacing the
        // view for a retry leaves any old closure with the old object.
        let attempt = attempt
        SsoAppleSignInButton(
            enabled: enabled,
            isProcessing: isProcessing,
            request: { request in
                attempt.begin(request, request: begin)
            },
            completion: { result in
                if attempt.complete(result, handle: complete) { finished() }
            }
        )
    }
}

/// Sign in with Apple in the shared look, on the native request: a tap makes
/// a new Apple ID request, `request` configures it, and the result of
/// running it through ASAuthorizationController goes to `completion`, as
/// SignInWithAppleButton's onRequest and onCompletion did. It presents over
/// the button's own window.
struct SsoAppleSignInButton: View {

    private let enabled: Bool
    private let isProcessing: Bool
    private let request: @MainActor (ASAuthorizationAppleIDRequest) -> Void
    private let completion: @MainActor (Result<ASAuthorization, Error>) -> Void

    #if os(iOS)
    // the window the authorization presents over
    @State private var hostingWindow = HostingWindow()
    #endif

    init(
        enabled: Bool = true,
        isProcessing: Bool = false,
        request: @escaping @MainActor (ASAuthorizationAppleIDRequest) -> Void,
        completion: @escaping @MainActor (Result<ASAuthorization, Error>) -> Void
    ) {
        self.enabled = enabled
        self.isProcessing = isProcessing
        self.request = request
        self.completion = completion
    }

    var body: some View {
        SsoSignInButton(provider: .apple, enabled: enabled, isProcessing: isProcessing) {
            let authorization = ASAuthorizationAppleIDProvider().createRequest()
            request(authorization)
            AppleIdAuthorization.perform(authorization, anchor: anchor, completion: completion)
        }
        #if os(iOS)
        .readsHostingWindow(hostingWindow)
        #endif
    }

    private var anchor: ASPresentationAnchor? {
        #if os(iOS)
        return hostingWindow.window
        #else
        return NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first
        #endif
    }
}

/// One run of an Apple ID request through ASAuthorizationController, the
/// controller SignInWithAppleButton runs: its result goes to the completion
/// once. One run at a time: a second tap before the first run's sheet shows
/// starts nothing, so its result can't take the first run's attempt. The
/// controller holds its delegate and its presentation provider weakly, so the
/// run in flight is held here, with its controller, until the controller
/// ends.
@MainActor
final class AppleIdAuthorization: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {

    // the run in flight
    private static var current: AppleIdAuthorization?

    private let anchor: ASPresentationAnchor
    private var completion: (@MainActor (Result<ASAuthorization, Error>) -> Void)?
    private var controller: ASAuthorizationController?

    private init(anchor: ASPresentationAnchor, completion: @escaping @MainActor (Result<ASAuthorization, Error>) -> Void) {
        self.anchor = anchor
        self.completion = completion
    }

    /// Runs `request` over `anchor`. With no window to present over, the
    /// run fails at once, as an authorization that failed.
    static func perform(
        _ request: ASAuthorizationAppleIDRequest,
        anchor: ASPresentationAnchor?,
        completion: @escaping @MainActor (Result<ASAuthorization, Error>) -> Void
    ) {
        guard current == nil else {
            print("[apple] an authorization is already running")
            return
        }
        guard let anchor else {
            print("[apple] no window to present the authorization over")
            completion(.failure(ASAuthorizationError(.failed)))
            return
        }
        let run = AppleIdAuthorization(anchor: anchor, completion: completion)
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = run
        controller.presentationContextProvider = run
        run.controller = controller
        current = run
        controller.performRequests()
    }

    /// Ends the run in flight, as its own Cancel does: the system closes its
    /// panel. The controller's callback then finds the run ended.
    static func cancel() {
        guard let run = current else {
            return
        }
        run.controller?.cancel()
        run.finish(.failure(ASAuthorizationError(.canceled)))
    }

    /// Hands the result over once, and lets the run go.
    private func finish(_ result: Result<ASAuthorization, Error>) {
        controller = nil
        if AppleIdAuthorization.current === self {
            AppleIdAuthorization.current = nil
        }
        guard let completion else {
            return
        }
        self.completion = nil
        completion(result)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(.success(authorization))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(.failure(error))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        anchor
    }
}
