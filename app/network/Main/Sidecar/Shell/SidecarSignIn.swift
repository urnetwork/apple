//
//  SidecarSignIn.swift
//  URnetwork
//
//  The ways back where only a new sign-in brings the Sidecar (session_ended
//  and person_unknown). The sdk says which one a person has; both are the
//  signed-in window's.
//

import SwiftUI

struct SidecarSignIn {
    /// A guest's, who could not come back after a sign-out: gives the account
    /// they have a way to sign in. The host asks again once it did.
    let addSignIn: () -> Void
    /// Out of the app alone, with the warning about a payout key that isn't
    /// saved: this device stays in its network, and the new sign-in finds what
    /// it has here
    let signOut: () -> Void
    /// The page that sells the Team plan, for a Team that isn't paid for yet.
    let openTeamPlan: () -> Void
}

extension SidecarSignIn {
    /// Asks before it signs in again, which signs the person out first.
    var again: KitConfirmation {
        KitConfirmation(
            title: sidecarText("sidecar_sign_in_again_title"),
            message: sidecarText("sidecar_sign_in_again_body"),
            action: KitAction(label: String(localized: "Sign out"), isDanger: true, run: signOut)
        )
    }
}

private struct SidecarSignInKey: EnvironmentKey {
    static let defaultValue: SidecarSignIn? = nil
}

extension EnvironmentValues {
    /// Nil outside the signed-in window, where a page shows neither button.
    var sidecarSignIn: SidecarSignIn? {
        get { self[SidecarSignInKey.self] }
        set { self[SidecarSignInKey.self] = newValue }
    }
}

extension SidecarHostState {
    /// What a guest does before a new sign-in, "" for everybody else.
    func comesFirst(_ signIn: SidecarSignIn?) -> String {
        action == .addSignIn && signIn != nil ? sidecarText("sidecar_add_sign_in_first") : ""
    }
}

extension View {
    /// Has the ways back over the signed-in window, for every page in it, and
    /// the question that the account menu's Sign out asks. `signOut` signs out
    /// of the app alone.
    func bringsSidecarBack(urApiService: UrApiServiceProtocol, signOut: @escaping () -> Void) -> some View {
        modifier(SidecarSignInHost(urApiService: urApiService, signOut: signOut))
    }
}

private struct SidecarSignInHost: ViewModifier {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @State private var isAdding = false

    let urApiService: UrApiServiceProtocol
    let signOut: () -> Void

    func body(content: Content) -> some View {
        content
            .modifier(SignOutQuestionHost(signOut: host.signOut))
            .modifier(SidecarEntryHost())
            .environment(\.sidecarSignIn, SidecarSignIn(
                addSignIn: { isAdding = true },
                signOut: signOut,
                openTeamPlan: { deepLinkRouter.open(.place(.account([.sidecar(.team(.plan))]))) }
            ))
            .signedInSheet(isPresented: $isAdding) {
                GuestConversionSheet(urApiService: urApiService)
            }
    }
}
