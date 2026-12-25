//
//  TeamInvitationHeldTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// The invitation between joining a Team and asking to be let in there: for the
/// one sign-in, and for nobody after it.
@MainActor
struct TeamInvitationHeldTests {
    private static let person = "0d1f2a00-0000-4000-8000-000000000001"
    private static let other = "0d1f2a00-0000-4000-8000-000000000002"
    private static let team = "0d1f2a00-0000-4000-8000-00000000000a"
    private static let home = "0d1f2a00-0000-4000-8000-00000000000b"

    private let invitation = TeamSecret("an invitation")!

    /// A sign-in as the server writes one: three parts, the middle one base64url
    /// without its padding.
    private func token(network: String?, user: String?) throws -> TeamSecret {
        var claims: [String: String] = [:]
        claims["network_id"] = network
        claims["user_id"] = user
        // more than ASCII, so that the two characters of base64url can come
        claims["network_name"] = "ÿþ?>~ üö"
        let payload = try JSONSerialization.data(withJSONObject: claims).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return TeamSecret("e30.\(payload).c2ln")!
    }

    private func signIn(network: String, user: String) -> TeamInvitationHeld.SignIn? {
        .init(networkId: network, userId: user)
    }

    @Test func itIsGivenToTheSignInItWasKeptFor() throws {
        let held = TeamInvitationHeld()
        held.keep(invitation, for: try token(network: Self.team, user: Self.person))
        #expect(held.invitation(for: signIn(network: Self.team, user: Self.person)) == invitation)
        // the sdk writes an id in small letters, and a token may not
        #expect(held.invitation(for: signIn(network: Self.team.uppercased(), user: Self.person)) == invitation)
        held.forget()
        #expect(held.invitation(for: signIn(network: Self.team, user: Self.person)) == nil)
    }

    /// The old sign-in can still be the one that is read for a moment after the
    /// switch, or none.
    @Test func theSwitchDoesNotLoseIt() throws {
        let held = TeamInvitationHeld()
        held.keep(invitation, for: try token(network: Self.team, user: Self.person))
        #expect(held.invitation(for: nil) == nil)
        #expect(held.invitation(for: signIn(network: Self.home, user: Self.person)) == nil)
        #expect(held.invitation(for: signIn(network: Self.team, user: Self.person)) == invitation)
    }

    /// The page that asks opens by itself once. Whoever closed it finds the
    /// invitation in its field when they open it.
    @Test func thePageThatAsksOpensByItselfOnce() throws {
        let held = TeamInvitationHeld()
        let team = signIn(network: Self.team, user: Self.person)
        #expect(!held.shows(for: team))
        held.keep(invitation, for: try token(network: Self.team, user: Self.person))
        #expect(!held.shows(for: nil))
        #expect(!held.shows(for: signIn(network: Self.home, user: Self.person)))
        #expect(held.shows(for: team))
        #expect(!held.shows(for: team))
        #expect(held.invitation(for: team) == invitation)
        // joining another Team is another invitation
        held.keep(invitation, for: try token(network: Self.team, user: Self.person))
        #expect(held.shows(for: team))
        held.forget()
        #expect(!held.shows(for: team))
    }

    @Test func somebodyElseNeverGetsItAndItIsGoneThen() throws {
        let held = TeamInvitationHeld()
        held.keep(invitation, for: try token(network: Self.team, user: Self.person))
        #expect(held.invitation(for: signIn(network: Self.team, user: Self.other)) == nil)
        #expect(held.invitation(for: signIn(network: Self.team, user: Self.person)) == nil)
    }

    /// A sign-in that doesn't say whose it is keeps none, and drops the one
    /// before.
    @Test func aSignInThatSaysNothingKeepsNone() throws {
        for unread in [
            try token(network: nil, user: Self.person), try token(network: Self.team, user: nil),
            try token(network: "", user: ""), TeamSecret("no token")!, TeamSecret("a.b.c")!, TeamSecret("..")!,
        ] {
            let held = TeamInvitationHeld()
            held.keep(invitation, for: try token(network: Self.team, user: Self.person))
            held.keep(invitation, for: unread)
            #expect(held.invitation(for: signIn(network: Self.team, user: Self.person)) == nil)
        }
        #expect(TeamInvitationHeld.SignIn(networkId: nil, userId: Self.person) == nil)
        #expect(TeamInvitationHeld.SignIn(networkId: Self.team, userId: "") == nil)
    }

    /// Nothing that prints a page's state may print it.
    @Test func aSecretIsInNoDescription() {
        #expect(TeamSecret("") == nil)
        #expect(!"\(invitation)".contains("invitation"))
        #expect(!String(reflecting: invitation).contains("an invitation"))
        var dumped = ""
        dump(invitation, to: &dumped)
        #expect(!dumped.contains("an invitation"))
    }
}
