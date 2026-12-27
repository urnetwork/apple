//
//  DeletedNetworkTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// The page of an account or a Team that was deleted, and what goes with it
/// from the device it was deleted on (owner decisions 1170, 1172, 1181).
struct DeletedNetworkTests {

    private func offer(_ unsavedId: String, unsaved: Int = 0, unread: Int = 0) -> DeletedNetworkScreen {
        DeletedNetworkScreen(
            stateId: "offer", unsavedId: unsavedId, unsavedSessionCount: unsaved, unreadSessionCount: unread, canErase: true
        )
    }

    @Test func itSaysWhatWasDeleted() {
        #expect(DeletedNetworkScreen(kindId: "account").title == sidecarText("deleted_network_account"))
        #expect(DeletedNetworkScreen(kindId: "team").title == sidecarText("deleted_network_team"))
        #expect(DeletedNetworkScreen(kindId: "either").title == sidecarText("deleted_network_either"))
        // one that a newer sdk names is neither to this app
        #expect(DeletedNetworkScreen(kindId: "other").title == sidecarText("deleted_network_either"))
    }

    /// The person reads what is saved nowhere else before they can erase it.
    @Test func anOfferSaysWhatGoesWithIt() {
        let body = sidecarText("deleted_network_body")
        #expect(offer("reading").lines == [body, sidecarText("deleted_network_checking")])
        #expect(offer("known").lines == [body])
        #expect(offer("known", unsaved: 3).lines == [body, sidecarText("deleted_network_unsaved", 3)])
        #expect(offer("known", unsaved: 1, unread: 2).lines == [
            body, sidecarText("deleted_network_unsaved", 1), sidecarText("deleted_network_unread", 2),
        ])
    }

    @Test func changesThatWereNeverSavedAreSaid() {
        var screen = offer("known")
        screen.unsavedChangeCount = 2
        #expect(screen.lines.last == sidecarText("deleted_network_unsaved_changes", 2))
        screen.isChangesUnread = true
        #expect(screen.lines.suffix(2) == [
            sidecarText("deleted_network_unsaved_changes", 2), sidecarText("deleted_network_unsaved_changes_unknown"),
        ])
        var unchecked = offer("unknown")
        unchecked.isChangesUnread = true
        #expect(unchecked.lines.last == sidecarText("deleted_network_unsaved_changes_unknown"))
    }

    /// Never silence, which would say that nothing is unsaved.
    @Test(arguments: ["unknown", "", "a newer answer"])
    func workThatNobodyCouldCheckIsSaid(unsavedId: String) {
        #expect(offer(unsavedId).lines == [sidecarText("deleted_network_body"), sidecarText("deleted_network_unchecked")])
    }

    @Test(arguments: [
        ("offer", [DeletedNetworkScreen.Act.notNow, .erase]),
        ("failed", [.notNow, .tryAgain]),
        ("waits", [.notNow]),
        ("erased", [.done]),
        ("erasing", []),
        // the page is away, and nothing stands between the person and the sign-in
        ("", []),
        ("a newer state", [.notNow]),
    ])
    func eachStateHasItsActs(stateId: String, acts: [DeletedNetworkScreen.Act]) {
        #expect(DeletedNetworkScreen(stateId: stateId).acts == acts)
        #expect(DeletedNetworkScreen(stateId: stateId).isShown == !stateId.isEmpty)
    }

    @Test func eachStateSaysWhereItStands() {
        for id in ["erasing", "failed", "waits", "erased"] {
            #expect(DeletedNetworkScreen(stateId: id).lines == [sidecarText("deleted_network_\(id)")])
        }
        #expect(DeletedNetworkScreen().lines.isEmpty)
    }

    /// Whoever deletes their account while they are signed in to a Team
    /// deletes another network: the Team and its payout key stay.
    @Test func onlyTheNetworkSignedInToTakesItsKeyWithIt() {
        let signIn = DeletingSignIn(device: nil, networkId: "team")
        #expect(signIn.isOf("team"))
        #expect(!signIn.isOf("own"))
        // the server didn't say which
        #expect(!signIn.isOf(""))
        #expect(!DeletingSignIn(device: nil, networkId: nil).isOf(""))
        #expect(!DeletingSignIn(device: nil, networkId: "").isOf(""))
    }

    /// Between the yes and the deletion the sign-ins at other companies end. Who
    /// signed out or in meanwhile keeps their account.
    @Test func theYesIsForTheSignInItWasGivenIn() {
        let signIn = DeletingSignIn(device: nil, networkId: "own")
        #expect(signIn.isStill(.init(device: nil, networkId: "own")))
        #expect(!signIn.isStill(.init(device: nil, networkId: "other")))
        #expect(!signIn.isStill(.init(device: nil, networkId: nil)))
    }
}
