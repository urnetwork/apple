//
//  GuestPurchaseGate.swift
//  URnetwork
//

import SwiftUI

/**
 * The in-place conversion of a legacy guest (see GuestAccount): the
 * add-sign-in-method sheet on the current network, then the jwt is re-signed
 * and the balance refetched. It never signs in to another network. An email or
 * phone added before, whose code was never entered, opens on its code instead
 * of the choice of a sign-in again.
 */
struct GuestConversionSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel

    let urApiService: UrApiServiceProtocol
    /// Called once the sign-in method was added (after the jwt re-sign and
    /// balance refetch were started): a purchase entry continues to its checkout.
    var onConverted: (() -> Void)? = nil

    /// The email or phone whose code is still to be entered, "" for none; nil
    /// while the account is read for one.
    @State private var codeUserAuth: String?

    var body: some View {
        Group {
            if let codeUserAuth {
                addAuthSheet(codeUserAuth: codeUserAuth)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            }
        }
        .task {
            if codeUserAuth == nil {
                codeUserAuth = await subscriptionBalanceViewModel.guestSignInCodeUserAuth()
            }
        }
    }

    private func addAuthSheet(codeUserAuth: String) -> some View {
        // The jwt re-sign and balance refetch wait for the code: refetching the
        // balance as soon as AddAuth succeeds clears the server's `guest`, which
        // swaps this sheet for the checkout in the middle of the code step.
        // Closing on the code step still lifts the guest state: the network has
        // a sign-in method now, verified at its first sign-in.
        AddAuthSheet(
            api: urApiService,
            networkUserViewModel: nil,
            codeUserAuth: codeUserAuth,
            onAdded: {
                signInMethodAdded()
                // verified: a purchase entry continues to its checkout
                onConverted?()
            },
            // closed on the code step: the guest state lifts, but the user
            // left, so the purchase closes with the sheet
            onClosedUnverified: {
                signInMethodAdded()
            }
        )
        .environmentObject(themeManager)
        .environmentObject(deviceManager)
        .environmentObject(snackbarManager)
        .environmentObject(connectWalletProviderViewModel)
    }

    private func signInMethodAdded() {
        GuestAccountConversion(
            session: DeviceGuestAccountSession(
                deviceManager: deviceManager,
                subscriptionBalanceViewModel: subscriptionBalanceViewModel
            )
        ).signInMethodAdded()
    }
}

/**
 * Wraps a purchase entry (upgrade sheet, welcome offer): on a server that
 * refuses a guest's payment, a legacy guest gets the in-place conversion
 * instead of the checkout, until its network has a sign-in method. On one that
 * takes it (`guest_can_pay`) the guest pays first, and is asked for the
 * sign-in after (GuestPaidSignInPresenter).
 *
 * The gate reads the server's guest status again as it opens (a balance
 * read), and follows it while it shows: a balance that reports a guest, or a
 * checkout the server refused as one (MainView's serverRefusedGuestPurchase),
 * swaps the checkout for the conversion. The checkout never waits for that
 * answer (`purchaseEntry`): a refreshed guest reads as an account until it
 * comes, and one that bought from the App Store meanwhile gets the conversion
 * over its paid screen (GuestSignInAfterPurchase).
 *
 * The conversion is presented over the gate, not as its content: the
 * add-sign-in sheet dismisses itself when it is done, and as the content it
 * closed the whole purchase sheet, so the user had to open the upgrade again.
 * Over the gate, its close lands on the checkout the user was opening once a
 * sign-in method was added (`purchaseEntry`), and closes the purchase sheet
 * when it was cancelled (`conversionClosed`).
 */
struct GuestPurchaseGate<Checkout: View>: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel

    @Environment(\.dismiss) private var dismiss

    let urApiService: UrApiServiceProtocol
    @ViewBuilder let checkout: () -> Checkout

    /// set by the conversion: the network has a sign-in method now, before the
    /// re-signed jwt and the refetched balance say so
    @State private var signInMethodAdded = false
    @State private var isPresentedConversion = false

    var body: some View {
        let entry = GuestAccount.purchaseEntry(
            isGuest: GuestAccount.isGuest(
                guestModeClaim: deviceManager.parsedJwt?.guestMode,
                serverGuest: subscriptionBalanceViewModel.isGuest
            ),
            guestCanPay: subscriptionBalanceViewModel.guestCanPay,
            purchaseUnderway: subscriptionManager.isPurchasing || subscriptionManager.purchaseSuccess,
            signInMethodAdded: signInMethodAdded
        )
        Group {
            switch entry {
            case .checkout:
                checkout()
                    .modifier(GuestSignInAfterPurchase(
                        urApiService: urApiService,
                        signInMethodAdded: signInMethodAdded
                    ))
            case .addSignInMethod:
                // under the conversion until it closes
                themeManager.currentTheme.backgroundColor.ignoresSafeArea()
            }
        }
        .onAppear {
            // the guest status from the network's live sign-in methods, not
            // whatever the last balance read said
            recheckGuest()
            if entry == .addSignInMethod {
                isPresentedConversion = true
            }
        }
        .onChange(of: entry) { entry in
            // the balance can report a guest after the sheet opened
            if entry == .addSignInMethod {
                isPresentedConversion = true
            }
        }
        // the signed-in screens' objects handed to the conversion
        // (signedInSheet), the direct download's deep link router included,
        // which the add sign-in sheet's browser sign-in reads
        .signedInSheet(
            isPresented: $isPresentedConversion,
            onDismiss: {
                if GuestAccount.conversionClosed(signInMethodAdded: signInMethodAdded) == .closePurchase {
                    dismiss()
                }
            }
        ) {
            GuestConversionSheet(
                urApiService: urApiService,
                onConverted: { signInMethodAdded = true }
            )
        }
    }

    /// Reads the balance again, and with it the server's guest status.
    private func recheckGuest() {
        Task {
            await subscriptionBalanceViewModel.fetchSubscriptionBalance()
        }
    }
}

/**
 * The conversion over an App Store purchase's paid screen, for a network that
 * turned out to be a legacy guest: the App Store takes the money before the
 * server hears of it, and nothing signs back in to a guest network. It opens
 * once, by itself, whichever is known first, the payment or the guest; closed
 * without a sign-in method, the paid screen stays. Where the server takes a
 * guest's payment, the request comes after the paid screen instead, for every
 * way to pay (GuestPaidSignInPresenter).
 */
struct GuestSignInAfterPurchase: ViewModifier {

    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel

    let urApiService: UrApiServiceProtocol
    /// The conversion that opened before this purchase added a sign-in method,
    /// and the guest signals have not caught up.
    var signInMethodAdded: Bool = false

    @State private var isPresentedConversion = false

    private var asksForSignIn: Bool {
        GuestAccount.asksForSignIn(
            purchased: subscriptionManager.purchaseSuccess,
            isGuest: !signInMethodAdded && GuestAccount.isGuest(
                guestModeClaim: deviceManager.parsedJwt?.guestMode,
                serverGuest: subscriptionBalanceViewModel.isGuest
            ),
            guestCanPay: subscriptionBalanceViewModel.guestCanPay
        )
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if asksForSignIn {
                    isPresentedConversion = true
                }
            }
            .onChange(of: asksForSignIn) { asks in
                if asks {
                    isPresentedConversion = true
                }
            }
            .signedInSheet(isPresented: $isPresentedConversion) {
                GuestConversionSheet(urApiService: urApiService)
            }
    }
}
