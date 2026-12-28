//
//  GuestPaidSignIn.swift
//  URnetwork
//
//  A guest that has paid (owner, 2026-12-22: "Pay first, sign-in after"): what
//  it paid for is on this device alone, and nothing could sign back in to it.
//
//  - It is asked to add a sign-in right after the payment, and again at every
//    start until one is added. The sdk says when (GuestSignIn, through
//    SubscriptionBalanceViewModel.guestSignInAsked); each time it can be put
//    off, until the next start.
//  - It is asked before a sign out, which would lose what it paid for, also
//    after the request was put off (the sdk's AsksBeforeSignOut). Closing the
//    question keeps the user signed in. An account that was deleted, or a
//    session another device ended, signs out without it.
//
//  Both open the in-place conversion (GuestConversionSheet).
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The question before a sign out, for the network that would lose what it
/// paid for.
@MainActor
final class GuestPaidSignOut: ObservableObject {

    static let shared = GuestPaidSignOut()

    /// the sign out waiting for the user's answer
    @Published private(set) var pending: (() -> Void)?
    private var stays: (() -> Void)?

    /// The network whose sign out is asked about, by the last balance read for
    /// it. It outlives the screens that read it: on macOS the app's menu signs
    /// out with no window open.
    private var askingNetworkId: String?

    /// The balance of `networkId` was read: a sign out from it `asks` first,
    /// or not.
    func read(networkId: String?, asks: Bool) {
        if asks {
            askingNetworkId = networkId
        } else if askingNetworkId == networkId {
            askingNetworkId = nil
        }
    }

    /// A sign out of `networkId` the user asked for: it runs at once, or waits
    /// for the question's Sign out anyway. `stays` runs when the user stays.
    func request(networkId: String?, signOut: @escaping () -> Void, stays: (() -> Void)? = nil) {
        if let networkId, networkId == askingNetworkId {
            pending = signOut
            self.stays = stays
        } else {
            signOut()
        }
    }

    /// Sign out anyway.
    func confirm() {
        let signOut = pending
        pending = nil
        stays = nil
        signOut?()
    }

    /// Closed any other way: the user stays signed in.
    func cancel() {
        let stays = stays
        pending = nil
        self.stays = nil
        stays?()
    }
}

/// The request, the question and the conversion both open, once on the
/// signed-in screens (MainView), whose objects it reads.
struct GuestPaidSignInPresenter: ViewModifier {

    let urApiService: UrApiServiceProtocol
    /// The welcome screen is still up.
    let welcoming: Bool

    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @ObservedObject private var signOut: GuestPaidSignOut = .shared
    @Environment(\.presentationActive) private var presentationActive

    @State private var isPresentedRequest = false
    @State private var isPresentedConversion = false
    #if os(iOS)
    @State private var hostingWindow = HostingWindow()
    #endif

    /// The request is due and none of its own screens is up.
    private var requestWaits: Bool {
        subscriptionBalanceViewModel.guestSignInAsked
            && presentationActive
            && !welcoming
            && !isPresentedRequest
            && !isPresentedConversion
            && signOut.pending == nil
    }

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .readsHostingWindow(hostingWindow)
            #endif
            // not over another screen: the paid screen the purchase shows, the
            // introduction, or any other sheet. It waits for that to close
            .task(id: requestWaits) {
                guard requestWaits else {
                    return
                }
                while !Task.isCancelled {
                    if nothingIsPresented {
                        isPresentedRequest = true
                        return
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
            .alert("Add a sign-in method", isPresented: $isPresentedRequest) {
                Button("Add a sign-in method") {
                    // asked for this start: closing the sheet without one
                    // doesn't ask again
                    subscriptionBalanceViewModel.putOffGuestSignIn()
                    isPresentedConversion = true
                }
                .accessibilityIdentifier("acceptance.guestPaid.addSignIn")
                Button("Not now", role: .cancel) {
                    subscriptionBalanceViewModel.putOffGuestSignIn()
                }
            } message: {
                Text("What you paid for is tied to this device. Add a sign-in method so you don't lose it if you lose the device.")
            }
            .alert("Sign out and lose what you paid for?", isPresented: Binding(
                get: { signOut.pending != nil },
                set: { presented in
                    if !presented {
                        signOut.cancel()
                    }
                }
            )) {
                Button("Add a sign-in method") {
                    signOut.cancel()
                    subscriptionBalanceViewModel.putOffGuestSignIn()
                    isPresentedConversion = true
                }
                .accessibilityIdentifier("acceptance.guestPaidSignOut.addSignIn")
                Button("Sign out anyway", role: .destructive) {
                    signOut.confirm()
                }
                .accessibilityIdentifier("acceptance.guestPaidSignOut.anyway")
                Button("Cancel", role: .cancel) {
                    signOut.cancel()
                }
            } message: {
                Text("You can't sign back in to this network yet, so you would lose what you paid for. Add a sign-in method first.")
            }
            .signedInSheet(isPresented: $isPresentedConversion) {
                GuestConversionSheet(urApiService: urApiService)
                    #if os(macOS)
                    .frame(minWidth: KitSpace.dialogWide, minHeight: 620)
                    #endif
            }
    }

    /// No sheet, cover or alert is up in the app.
    private var nothingIsPresented: Bool {
        #if os(iOS)
        guard let root = hostingWindow.window?.rootViewController else {
            return false
        }
        return root.presentedViewController == nil
        #else
        return NSApplication.shared.windows.allSatisfy { $0.attachedSheet == nil }
        #endif
    }
}
