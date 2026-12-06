//
//  SsoSignInStack.swift
//  URnetwork
//
//  The single sign-on stack of the login screen and of the add sign-in
//  method sheet: Google, Apple, Microsoft and X, in that order, as buttons of
//  one look (SsoSignInButton). A provider shows only when the api completes
//  its sign-in (GET /auth/sign-in-methods) and this build can run its flow,
//  so a provider the server has no configuration for never shows a button
//  that fails, and a new provider's button can ship before its server part
//  is live. The order and the filter are the sdk's (SignInStack, sdk
//  sso_sign_in_methods.go): until the api answers, and when its answer can't
//  be read, the api's list is the sdk's default, Google and Apple.
//

import Foundation
import URnetworkSdk

/// A single sign-on provider of the stack. The raw value is the sdk's name
/// for it (SignInMethod*), which is also its auth_jwt_type.
enum SsoProvider: String, CaseIterable, Hashable, Identifiable {
    case google
    case apple
    case microsoft
    case x

    var id: String { rawValue }

    /// The button's label.
    var signInTitle: String {
        switch self {
        case .google:
            return String(localized: "Sign in with Google")
        case .apple:
            return String(localized: "Sign in with Apple")
        case .microsoft:
            return String(localized: "Sign in with Microsoft")
        case .x:
            return String(localized: "Sign in with X")
        }
    }
}

enum SsoSignInStack {

    /// The providers a build can run: Google and Apple where the build has
    /// their native flow or the browser flow (BrowserSso), Microsoft and X on
    /// every build, through the browser with the api's client
    /// (ApiBrowserSignIn).
    static func buildProviders(googleAvailable: Bool, appleAvailable: Bool) -> [SsoProvider] {
        var providers: [SsoProvider] = []
        if googleAvailable {
            providers.append(.google)
        }
        if appleAvailable {
            providers.append(.apple)
        }
        providers.append(contentsOf: [.microsoft, .x])
        return providers
    }

    /// This build's providers: the login screen's flows (LoginFullButtons),
    /// which the add sign-in method sheet runs too.
    static var buildProviders: [SsoProvider] {
        buildProviders(
            googleAvailable: Config.isGoogleSignInConfigured || Config.isBrowserSignInAvailable,
            appleAvailable: Config.isAppleSignInConfigured || Config.isBrowserSignInAvailable
        )
    }

    /// The stack to show, in its order: the providers the api lists that the
    /// build runs too (sdk SignInStack). `apiMethods` is the api's answer
    /// (Api.GetSignInMethods); nil, before the answer, is the sdk's default
    /// list.
    static func providers(apiMethods: SdkStringList?, buildProviders: [SsoProvider]) -> [SsoProvider] {
        guard let stack = SdkSignInStack(apiMethods, stringList(buildProviders.map { $0.rawValue })) else {
            return []
        }
        var providers: [SsoProvider] = []
        for i in 0..<stack.len() {
            // the sdk lists only the providers it knows, which are these
            if let provider = SsoProvider(rawValue: stack.get(i)) {
                providers.append(provider)
            }
        }
        return providers
    }

    /// `values` as the sdk's list.
    static func stringList(_ values: [String]) -> SdkStringList? {
        let list = SdkNewStringList()
        for value in values {
            list?.add(value)
        }
        return list
    }
}
