//
//  AccountSignIn.swift
//  URnetwork
//
//  Signing in to the account again while this device stays signed in. The
//  server can refuse the account's sign-in alone (AccountSignInNotice): this
//  device keeps its own, stays connected, and only the pages that administer
//  the account ask for a new one. The person signs in on the app's own
//  sign-in pages, and DeviceManager.keepAccountSignIn keeps the answer beside
//  the device. A Mac offers it on the notice and on those pages, and every
//  build before a payment that only the person can make (ComputeSignInStep).
//

import SwiftUI
import URnetworkSdk

/// What a sign-in to the account did.
enum AccountSignInEnd: Equatable {
    /// the account's pages work again
    case kept
    /// the person signed in to another account; nothing changed
    case otherAccount
    /// it couldn't be used or stored; nothing changed
    case failed
    /// a sign-out, another network or a later try took its place
    case retired

    init(outcome: String) {
        switch outcome {
        case SdkAccountSignInKept:
            self = .kept
        case SdkAccountSignInOtherAccount:
            self = .otherAccount
        default:
            self = .failed
        }
    }

    /// What the sign-in page says, or nil where it closes.
    var message: String? {
        switch self {
        case .kept, .retired:
            return nil
        case .otherAccount:
            return sidecarText("account_sign_in_other_account")
        case .failed:
            return sidecarText("account_sign_in_not_kept")
        }
    }
}

/// One opening of the sign-in to the account.
struct AccountSignInAttempt: Identifiable {
    let id = UUID()
    /// runs once the sign-in is kept: the page behind it reads again
    let kept: () -> Void
}

/// Opens the sign-in to the account over the window (ContentView).
struct AccountSignInAction {
    let run: (_ kept: @escaping () -> Void) -> Void

    func callAsFunction(kept: @escaping () -> Void) {
        run(kept)
    }
}

private struct AccountSignInKey: EnvironmentKey {
    static let defaultValue: AccountSignInAction? = nil
}

extension EnvironmentValues {
    /// Nil where the window offers none: on an iPhone, and in a preview.
    var signInToAccount: AccountSignInAction? {
        get { self[AccountSignInKey.self] }
        set { self[AccountSignInKey.self] = newValue }
    }
}

/// "Sign in" under the line of a page that needs the account's sign-in.
/// Nothing where the window offers none.
struct AccountSignInButton: View {

    /// the page's read again
    let kept: () -> Void

    @Environment(\.signInToAccount) private var signInToAccount

    var body: some View {
        if let signInToAccount {
            Button("Sign in") {
                signInToAccount(kept: kept)
            }
        }
    }
}

/// The app's sign-in pages over the window, for the account this device is
/// already in: with no way to make an account or to change the network api.
struct AccountSignInSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    let api: SdkApi
    /// what it is for, "" where the page behind it says so
    var why = ""
    let kept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if !why.isEmpty {
                    KitPlainText(text: why)
                        .padding(KitSpace.l)
                }
                signIn
            }
            // the window's own line is under the sheet
            UrSnackBar(message: snackbarManager.message, isVisible: snackbarManager.isVisible, onTap: snackbarManager.dismiss)
                .padding(.bottom, 50)
        }
        .background(themeManager.currentTheme.backgroundColor)
        #if os(macOS)
        .frame(minWidth: KitSpace.dialogWide, minHeight: 640)
        #endif
    }

    private var signIn: some View {
        LoginNavigationView(
            api: api,
            loginOrigin: deviceManager.networkLoginOrigin,
            cancel: dismiss,
            signsInAgain: true
        ) { login, request in
            let end = await deviceManager.keepAccountSignIn(login, request: request)
            if let message = end.message {
                snackbarManager.showSnackbar(message: message)
            } else if end == .kept {
                kept()
                dismiss()
            }
        }
    }
}
