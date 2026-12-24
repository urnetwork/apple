//
//  TeamInvitationHeld.swift
//  URnetwork
//
//  The invitation with which a person just joined a Team, until their first
//  device there asked to be let in with it (DESIGN-UI TM2). The switch into the
//  Team builds the window anew, so it can't stay in a field. It is in memory
//  alone, for the one sign-in that the server gave for it, and never in a file,
//  a log, a restored page or the clipboard.
//

import Foundation

@MainActor
final class TeamInvitationHeld {
    static let shared = TeamInvitationHeld()

    /// Whose sign-in it is, and to which network.
    struct SignIn: Equatable {
        let networkId: String
        let userId: String

        init?(networkId: String?, userId: String?) {
            guard let networkId, let userId, !networkId.isEmpty, !userId.isEmpty else { return nil }
            self.networkId = networkId.lowercased()
            self.userId = userId.lowercased()
        }

        /// As the token says it. Nothing is let in by this: it only tells for
        /// whom the invitation is held.
        init?(byJwt: TeamSecret) {
            let parts = byJwt.text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
            guard let data = Data(base64Encoded: payload),
                  let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            self.init(networkId: claims["network_id"] as? String, userId: claims["user_id"] as? String)
        }
    }

    private var held: (invitation: TeamSecret, signIn: SignIn)?
    /// the page that asks opened by itself for it, which it does once
    private var isShown = false

    /// Keeps it for the sign-in to the Team, in place of any other. A sign-in
    /// that doesn't say whose it is keeps none.
    func keep(_ invitation: TeamSecret, for byJwt: TeamSecret) {
        held = SignIn(byJwt: byJwt).map { (invitation, $0) }
        isShown = false
    }

    /// The one for this sign-in, nil for none. Once somebody else is signed in
    /// it is gone.
    func invitation(for signIn: SignIn?) -> TeamSecret? {
        guard let signIn, let held else { return nil }
        guard held.signIn.userId == signIn.userId else {
            forget()
            return nil
        }
        return held.signIn == signIn ? held.invitation : nil
    }

    /// Whether the page that asks opens by itself for this sign-in now: once,
    /// and then only where the person opens it, who may have closed it to ask
    /// later.
    func shows(for signIn: SignIn?) -> Bool {
        guard invitation(for: signIn) != nil, !isShown else { return false }
        isShown = true
        return true
    }

    func forget() { held = nil }
}
