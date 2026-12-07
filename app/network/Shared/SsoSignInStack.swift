//
//  SsoSignInStack.swift
//  URnetwork
//
//  The single sign-on stack of the login screen and of the add sign-in
//  method sheet: Google, Apple, Microsoft and X, in that order, as buttons of
//  one look (SsoSignInButton). The stack is the sdk's (SignInStack, sdk
//  sso_sign_in_methods.go): its default list, which names Google, Apple,
//  Microsoft and X once the sdk's default change lands, filtered to the
//  providers this build can run. The app asks the api nothing when a sign-in
//  screen opens (owner, 2026-12-07: "assume microsoft and x will be there on
//  the next app release. we can't ping the api when the app opens"), so the
//  screens make no request before the user signs in.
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

    /// The stack to show, in its order: the sdk's default list of the
    /// providers the build runs (sdk SignInStack with no api list).
    static func providers(buildProviders: [SsoProvider]) -> [SsoProvider] {
        guard let stack = SdkSignInStack(nil, stringList(buildProviders.map { $0.rawValue })) else {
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
