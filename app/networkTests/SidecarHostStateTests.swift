//
//  SidecarHostStateTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * What a screen says in the place of its content: which words each state has,
 * whether a button helps, and when an outline stands there instead. The words
 * and the states are Android's (SidecarStatePresentation.kt).
 */
struct SidecarHostStateTests {

    @Test func eachStateHasItsWords() {
        let words: [(SidecarHostState, String)] = [
            (.off, "sidecar_state_off"),
            (.notSignedIn, "sidecar_state_not_signed_in"),
            (.paused, "sidecar_state_paused"),
            (.starting, "sidecar_state_starting"),
            (.locked(), "sidecar_state_locked"),
            (.unenrolled(reason: ""), "sidecar_state_setting_up"),
            (.unenrolled(reason: "expired"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "refused"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "parent_lost"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "session_ended"), "sidecar_state_session_ended"),
            (.unenrolled(reason: "keystore_lost"), "sidecar_state_keystore_lost"),
            (.unenrolled(reason: "a newer reason"), "sidecar_state_unenrolled"),
            (.setUp(isAsked: false), "set_up_title"),
            (.setUp(isAsked: true), "sidecar_state_setting_up"),
            (.waiting(by: "device"), "waiting_line_device"),
            (.waiting(by: "admin"), "waiting_line_admin"),
            (.waiting(by: "code"), "waiting_code_now"),
            (.waiting(by: "nobody"), "waiting_nobody"),
            (.waiting(by: "removed"), "waiting_code_removed"),
            (.waiting(by: "restore"), "storage_restore_under_way"),
            (.waiting(by: "restore_words"), "storage_restore_needs_you"),
            (.waiting(by: ""), ""),
            (.offline(reason: ""), "sidecar_state_offline"),
            (.offline(reason: "subprotocol_store_failed"), "sidecar_state_store_failed"),
            (.online, "sidecar_state_online"),
            (.revoked, "sidecar_state_revoked"),
            (.unavailable(code: "not_preview"), "sidecar_state_not_preview"),
            (.unavailable(code: "other_sign_in"), "sidecar_state_other_sign_in"),
            (.unavailable(code: "enroll_refused"), "sidecar_state_enroll_refused"),
            (.unavailable(code: "team_unpaid"), "sidecar_state_team_unpaid"),
            (.unavailable(code: "no_connection"), "sidecar_state_no_connection"),
            (.unavailable(code: "no_answer"), "sidecar_state_no_answer"),
            (.unavailable(code: "keystore_failed"), "sidecar_state_keystore_failed"),
            (.unavailable(code: "open_failed"), "sidecar_state_open_failed"),
            (.unavailable(code: "a newer code"), "sidecar_state_unavailable"),
        ]
        for (state, id) in words {
            #expect(state.wordsId == id)
        }
    }

    @Test func retryIsOfferedWhereItMayHelp() {
        #expect(SidecarHostState.unavailable(code: "open_failed", canRetry: true).action == .retry)
        #expect(SidecarHostState.unavailable(code: "not_preview").action == nil)
        #expect(SidecarHostState.locked(canRetry: true).action == .retry)
        #expect(SidecarHostState.locked().action == nil)
        #expect(SidecarHostState.offline(reason: "").action == nil)
    }

    /// Its words say what comes first, so the server's own are left out, and who
    /// can't buy the plan asks again.
    @Test func aTeamThatIsNotPaidForSaysSoOnce() {
        let unpaid = SidecarAppReading(
            state: "unavailable", reason: "team_unpaid", message: "refused", canRetry: true
        ).hostState
        #expect(unpaid.isTeamUnpaid)
        #expect(unpaid.message.isEmpty)
        #expect(unpaid.action == .retry)
        let refused = SidecarHostState.unavailable(code: "enroll_refused", message: "refused", canRetry: true)
        #expect(!refused.isTeamUnpaid)
        #expect(refused.message == "refused")
    }

    /// A device that isn't in its network yet leads to the page that brings it
    /// in, but for one that starts it already, and one that was removed.
    @Test func aDeviceThatIsNotInItsNetworkLeadsToItsPage() {
        #expect(SidecarHostState.setUp(isAsked: false).action == .setUp)
        #expect(SidecarHostState.setUp(isAsked: true).action == nil)
        for by in ["device", "admin", "code", "nobody", ""] {
            #expect(SidecarHostState.waiting(by: by).action == .showWaiting)
        }
        #expect(SidecarHostState.waiting(by: "restore").action == .showRestore)
        #expect(SidecarHostState.waiting(by: "restore_words").action == .showRestore)
        #expect(SidecarHostState.waiting(by: "removed").action == nil)
        #expect(SidecarHostState.waiting(by: "removed", signIn: .signInAgain).action == .signInAgain)
        // one that lost its keys has two ways back, before any new sign-in
        #expect(SidecarHostState.unenrolled(reason: "keystore_lost", signIn: .signInAgain).action == .showLostKeys)
        #expect(SidecarHostState.unenrolled(reason: "session_ended", signIn: .signInAgain).action == .signInAgain)
        // they say what they wait for, and draw no outline
        #expect(!SidecarHostState.setUp(isAsked: false).isWorking)
        #expect(!SidecarHostState.setUp(isAsked: true).isWorking)
        #expect(!SidecarHostState.waiting(by: "").isWorking)
    }

    @Test func aPhonesStatesAreTheHostsOwn() {
        let states: [(SidecarAppReading, SidecarHostState)] = [
            (SidecarAppReading(state: "off"), .off),
            (SidecarAppReading(state: "not_signed_in"), .notSignedIn),
            (SidecarAppReading(state: "paused"), .paused),
            (SidecarAppReading(state: "starting"), .starting),
            (SidecarAppReading(state: "locked", canRetry: true), .locked(canRetry: true)),
            (SidecarAppReading(state: "unenrolled", reason: "expired"), .unenrolled(reason: "expired")),
            (SidecarAppReading(state: "offline", reason: "a reason"), .offline(reason: "a reason")),
            (SidecarAppReading(state: "online"), .online),
            (SidecarAppReading(state: "revoked"), .revoked),
            (SidecarAppReading(state: "set_up"), .setUp(isAsked: false)),
            (SidecarAppReading(state: "set_up", reason: "asked"), .setUp(isAsked: true)),
            (SidecarAppReading(state: "waiting", reason: "device"), .waiting(by: "device")),
            (
                SidecarAppReading(state: "waiting", reason: "removed", signInActId: "sign_in_again"),
                .waiting(by: "removed", signIn: .signInAgain)
            ),
            (
                SidecarAppReading(state: "unavailable", reason: "enroll_refused", message: "no", canRetry: true),
                .unavailable(code: "enroll_refused", message: "no", canRetry: true)
            ),
        ]
        for (reading, state) in states {
            #expect(reading.hostState == state)
        }
    }

    @Test func aStateNobodyKnowsIsNotOneToActIn() {
        let state = SidecarAppReading(state: "napping", canRetry: true).hostState
        #expect(state == .unavailable(code: "unknown_state"))
        #expect(state.action == nil)
        #expect(!state.isWorking)
    }

    /// The screens keep what they had through a pause, and never open on a
    /// Sidecar that isn't set up for this sign-in.
    @Test func aScreenHoldsItsSidecarThroughAPauseAlone() {
        #expect(SidecarAppReading(state: "online", runs: true, shows: true, sessionId: 4).isShown(heldId: nil))
        #expect(SidecarAppReading(state: "paused", shows: true, sessionId: 4).isShown(heldId: 4))
        #expect(!SidecarAppReading(state: "paused", shows: true, sessionId: 4).isShown(heldId: nil))
        // closed while the person was away, and opened again
        #expect(!SidecarAppReading(state: "starting", shows: true, sessionId: 5).isShown(heldId: 4))
        #expect(!SidecarAppReading(state: "starting", shows: true, sessionId: 0).isShown(heldId: 4))
        #expect(!SidecarAppReading(state: "unenrolled", sessionId: 4).isShown(heldId: 4))
    }

    /// The pages that bring a device in have the Sidecar no other screen has,
    /// and never one of a person who left.
    @Test func aDeviceThatIsNotInItsNetworkHasASidecarForItsOwnPagesAlone() {
        for state in ["set_up", "waiting"] {
            let reading = SidecarAppReading(state: state, sessionId: 4)
            #expect(reading.isOpen)
            #expect(!reading.isShown(heldId: nil))
            #expect(!reading.isShown(heldId: 4))
        }
        #expect(!SidecarAppReading(state: "set_up", sessionId: 0).isOpen)
        #expect(!SidecarAppReading(state: "set_up", forgets: true, sessionId: 4).isOpen)
    }

    /// With `shows` the next person's Sidecar is on its way, and the screens
    /// start empty.
    @Test func aScreenForgetsAPersonWhoLeft() {
        #expect(!SidecarAppReading(state: "starting", shows: true, forgets: true, sessionId: 4).isShown(heldId: 4))
        #expect(!SidecarAppReading(state: "online", runs: true, shows: true, forgets: true, sessionId: 4).isShown(heldId: 4))
    }

    @Test func aSignInThatNamesNobodyAsksForAnother() {
        let state = SidecarAppReading(state: "unavailable", reason: "person_unknown", forgets: true).hostState
        #expect(state.wordsId == "sidecar_state_not_signed_in")
        #expect(state.action == nil)
    }

    /// The sdk says who may have which. Before that, or by an act of a later
    /// sdk, there is no button.
    @Test func aNewSignInIsOfferedAsTheSdkSays() {
        for (id, action) in [
            ("add_sign_in", SidecarHostAction.addSignIn), ("sign_in_again", .signInAgain), ("", nil), ("a newer act", nil),
        ] as [(String, SidecarHostAction?)] {
            for (state, reason) in [("unenrolled", "session_ended"), ("unavailable", "person_unknown")] {
                let read = SidecarAppReading(state: state, reason: reason, signInActId: id).hostState
                #expect(read.action == action)
                #expect(!read.isWorking)
            }
        }
        // what asking again mends needs no new sign-in
        let failed = SidecarAppReading(state: "unavailable", reason: "open_failed", canRetry: true).hostState
        #expect(failed.action == .retry)
    }

    /// Outside the signed-in window no page adds a sign-in, so nothing speaks
    /// of one.
    @Test func aGuestIsToldWhatComesFirstWhereTheyCanDoIt() {
        let ways = SidecarSignIn(addSignIn: {}, signOut: {}, openTeamPlan: {})
        let guest = SidecarHostState.unenrolled(reason: "session_ended", signIn: .addSignIn)
        #expect(!guest.comesFirst(ways).isEmpty)
        #expect(guest.comesFirst(nil).isEmpty)
        #expect(SidecarHostState.unenrolled(reason: "session_ended", signIn: .signInAgain).comesFirst(ways).isEmpty)
    }

    @Test func anOutlineStandsOnlyWhileSomethingIsOnItsWay() {
        #expect(SidecarHostState.starting.isWorking)
        #expect(SidecarHostState.paused.isWorking)
        #expect(SidecarHostState.unenrolled(reason: "").isWorking)
        #expect(!SidecarHostState.unenrolled(reason: "session_ended").isWorking)
        #expect(!SidecarHostState.locked().isWorking)
        #expect(!SidecarHostState.revoked.isWorking)
    }
}
