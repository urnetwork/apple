//
//  SidecarSignOutTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// The sign-out from its question to its end, with what asks faked.
@MainActor
struct SidecarSignOutTests {

    private final class Asking: SignOutAsking {
        var next = SignOutScreen()
        private(set) var calls: [String] = []
        private var changed: (() -> Void)?

        func listen(_ changed: @escaping () -> Void) -> () -> Void {
            self.changed = changed
            return { [weak self] in self?.changed = nil }
        }

        func start() { calls.append("start") }
        func close() { calls.append("close") }
        func read(after held: SignOutScreen?) -> SignOutScreen? { next }
        func ask(onlyIfLost: Bool) { calls.append(onlyIfLost ? "ask if lost" : "ask") }
        func signOut(_ version: Int64) { calls.append("signOut \(version)") }
        func deleteStorageAndSignOut(_ version: Int64) { calls.append("delete \(version)") }
        func leaveStorageAndSignOut(_ version: Int64) { calls.append("leaveStorage \(version)") }
        func signOutAndLeave(_ version: Int64) { calls.append("leave \(version)") }
        func tryAgain() { calls.append("tryAgain") }

        func say(_ next: SignOutScreen) async {
            self.next = next
            changed?()
            // the holder reads on the main queue
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        }
    }

    @Test func withoutASidecarTheAppSignsOutAtOnce() {
        var ends = 0
        SidecarSignOut { nil }.begin { ends += 1 }
        #expect(ends == 1)
    }

    @Test func aDeviceInNoNetworkIsAskedNothing() {
        let asking = Asking()
        asking.next = SignOutScreen(stepId: "done")
        var ends = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin { ends += 1 }
        #expect(ends == 1)
        #expect(signOut.screen == nil)
        #expect(asking.calls == ["start", "ask", "close"])
    }

    @Test func theAppSignsOutOnceTheDeviceIsOutOfItsNetwork() async {
        let asking = Asking()
        asking.next = SignOutScreen(version: 1, stepId: "ask")
        var ends = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin { ends += 1 }
        // the same tap again
        signOut.begin { ends += 10 }
        guard let shown = signOut.screen else {
            Issue.record("nothing is asked")
            return
        }
        // a yes is to what was shown, whatever came since
        await asking.say(SignOutScreen(version: 2, stepId: "ask", isStorageHosted: true))
        signOut.answer(.signOut, to: shown)
        #expect(asking.calls.last == "signOut 1")
        await asking.say(SignOutScreen(version: 3, stepId: "signing_out"))
        #expect(ends == 0)
        // on its way it can't be taken back
        signOut.cancel()
        #expect(signOut.screen?.isSigningOut == true)
        await asking.say(SignOutScreen(version: 4, stepId: "done"))
        #expect(ends == 1)
        #expect(signOut.screen == nil)
    }

    @Test func aNoLeavesEverythingAsItIs() async {
        let asking = Asking()
        asking.next = SignOutScreen(version: 1, stepId: "ask", isLastDevice: true)
        var ends = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin { ends += 1 }
        signOut.cancel()
        #expect(signOut.screen == nil)
        #expect(asking.calls == ["start", "ask", "close"])
        // a way to another page is a no too
        signOut.begin { ends += 1 }
        if let shown = signOut.screen {
            signOut.answer(.createCode, to: shown)
        }
        #expect(signOut.screen == nil)
        await asking.say(SignOutScreen(version: 5, stepId: "done"))
        #expect(ends == 0)
    }

    /// To another network (decision 1250): what would be lost is asked about,
    /// and where nothing would be, nothing comes up and goes again.
    @Test func aSwitchAsksOnlyWhereSomethingWouldBeLost() async {
        let asking = Asking()
        var ends = 0
        var stays = 0
        let signOut = SidecarSignOut { asking }
        // the sdk shows no step until the question, or until it takes long
        signOut.begin(onlyIfLost: true, signedOut: { ends += 1 }, stays: { stays += 1 })
        #expect(asking.calls == ["start", "ask if lost"])
        #expect(signOut.screen == nil)
        await asking.say(SignOutScreen(version: 2, stepId: "done"))
        #expect(ends == 1)
        #expect(stays == 0)

        asking.next = SignOutScreen(version: 1)
        signOut.begin(onlyIfLost: true, signedOut: { ends += 1 }, stays: { stays += 1 })
        await asking.say(SignOutScreen(version: 2, stepId: "ask", unsavedId: "known", unsavedSessionCount: 1))
        #expect(signOut.screen?.stepId == "ask")
        #expect(ends == 1)
    }

    /// What this device alone kept goes with it, and stays where the person
    /// leaves everything here: the next sign-in finds it.
    @Test func onlyADeviceThatLeavesItsNetworkForgets() async {
        for (stepId, act, forgets) in [("ask", SignOutScreen.Act.signOut, 1), ("shared", .leave, 0), ("failed", .leave, 0)] {
            let asking = Asking()
            asking.next = SignOutScreen(version: 1, stepId: stepId)
            var left = 0
            var ends = 0
            let signOut = SidecarSignOut(open: { asking }, left: { left += 1 })
            signOut.begin { ends += 1 }
            if let shown = signOut.screen {
                signOut.answer(act, to: shown)
            }
            await asking.say(SignOutScreen(version: 2, stepId: "done"))
            #expect(ends == 1)
            #expect(left == forgets)
        }
    }

    /// Whoever cancels a switch can choose again on the page they came from.
    @Test func aCancelledSwitchTellsThePageOnce() async {
        let asking = Asking()
        asking.next = SignOutScreen(version: 1, stepId: "ask", isLastDevice: true)
        var ends = 0
        var stays = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin(onlyIfLost: true, signedOut: { ends += 1 }, stays: { stays += 1 })
        signOut.cancel()
        // the sheet says it again as it closes
        signOut.cancel()
        #expect(stays == 1)
        #expect(ends == 0)

        // on its way it can't be taken back, so nobody stays
        asking.next = SignOutScreen(version: 1, stepId: "signing_out")
        signOut.begin(onlyIfLost: true, signedOut: { ends += 1 }, stays: { stays += 1 })
        signOut.cancel()
        #expect(stays == 1)
        // and another sign-in is no answer
        signOut.forget()
        #expect(stays == 1)
        #expect(ends == 0)
    }

    /// The page that asked for a switch would wait for an answer for ever.
    @Test func aSwitchWhileAnotherQuestionIsUpStays() {
        let asking = Asking()
        asking.next = SignOutScreen(version: 1, stepId: "ask", isLastDevice: true)
        var ends: [String] = []
        var stays = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin { ends.append("sign out") }
        signOut.begin(onlyIfLost: true, signedOut: { ends.append("switch") }, stays: { stays += 1 })
        #expect(stays == 1)
        #expect(asking.calls == ["start", "ask"])
        // the question that is up is still the first one's
        signOut.cancel()
        #expect(stays == 1)
        #expect(ends.isEmpty)
    }

    /// The sign-in ended by itself: nobody is signed out for it.
    @Test func anotherSignInEndsTheQuestion() async {
        let asking = Asking()
        asking.next = SignOutScreen(version: 1, stepId: "signing_out")
        var ends = 0
        let signOut = SidecarSignOut { asking }
        signOut.begin { ends += 1 }
        signOut.forget()
        await asking.say(SignOutScreen(version: 2, stepId: "done"))
        #expect(ends == 0)
        #expect(signOut.screen == nil)
    }
}
