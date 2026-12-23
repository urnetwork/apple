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
            (.locked, "sidecar_state_locked"),
            (.unenrolled(reason: ""), "sidecar_state_setting_up"),
            (.unenrolled(reason: "expired"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "refused"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "parent_lost"), "sidecar_state_signing_in_again"),
            (.unenrolled(reason: "session_ended"), "sidecar_state_session_ended"),
            (.unenrolled(reason: "keystore_lost"), "sidecar_state_keystore_lost"),
            (.unenrolled(reason: "a newer reason"), "sidecar_state_unenrolled"),
            (.offline(reason: ""), "sidecar_state_offline"),
            (.offline(reason: "subprotocol_store_failed"), "sidecar_state_store_failed"),
            (.online, "sidecar_state_online"),
            (.revoked, "sidecar_state_revoked"),
            (.unavailable(code: "not_preview"), "sidecar_state_not_preview"),
            (.unavailable(code: "enroll_refused"), "sidecar_state_enroll_refused"),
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
        #expect(SidecarHostState.offline(reason: "").action == nil)
    }

    @Test func aPhonesStatesAreTheHostsOwn() {
        let states: [(SidecarPhoneReading, SidecarHostState)] = [
            (SidecarPhoneReading(state: "off"), .off),
            (SidecarPhoneReading(state: "not_signed_in"), .notSignedIn),
            (SidecarPhoneReading(state: "paused"), .paused),
            (SidecarPhoneReading(state: "starting"), .starting),
            (SidecarPhoneReading(state: "locked"), .locked),
            (SidecarPhoneReading(state: "unenrolled", reason: "expired"), .unenrolled(reason: "expired")),
            (SidecarPhoneReading(state: "offline", reason: "a reason"), .offline(reason: "a reason")),
            (SidecarPhoneReading(state: "online"), .online),
            (SidecarPhoneReading(state: "revoked"), .revoked),
            (
                SidecarPhoneReading(state: "unavailable", reason: "enroll_refused", message: "no", canRetry: true),
                .unavailable(code: "enroll_refused", message: "no", canRetry: true)
            ),
        ]
        for (reading, state) in states {
            #expect(reading.hostState == state)
        }
    }

    @Test func aStateNobodyKnowsIsNotOneToActIn() {
        let state = SidecarPhoneReading(state: "napping", canRetry: true).hostState
        #expect(state == .unavailable(code: "unknown_state"))
        #expect(state.action == nil)
        #expect(!state.isWorking)
    }

    /// The screens keep what they had through a pause, and never open on a
    /// Sidecar that isn't set up for this sign-in.
    @Test func aScreenHoldsItsSidecarThroughAPauseAlone() {
        #expect(SidecarPhoneReading(state: "online", runs: true, shows: true, sessionId: 4).isShown(heldId: nil))
        #expect(SidecarPhoneReading(state: "paused", shows: true, sessionId: 4).isShown(heldId: 4))
        #expect(!SidecarPhoneReading(state: "paused", shows: true, sessionId: 4).isShown(heldId: nil))
        // closed while the person was away, and opened again
        #expect(!SidecarPhoneReading(state: "starting", shows: true, sessionId: 5).isShown(heldId: 4))
        #expect(!SidecarPhoneReading(state: "starting", shows: true, sessionId: 0).isShown(heldId: 4))
        #expect(!SidecarPhoneReading(state: "unenrolled", sessionId: 4).isShown(heldId: 4))
    }

    /// With `shows` the next person's Sidecar is on its way, and the screens
    /// start empty.
    @Test func aScreenForgetsAPersonWhoLeft() {
        #expect(!SidecarPhoneReading(state: "starting", shows: true, forgets: true, sessionId: 4).isShown(heldId: 4))
        #expect(!SidecarPhoneReading(state: "online", runs: true, shows: true, forgets: true, sessionId: 4).isShown(heldId: 4))
    }

    @Test func aSignInThatNamesNobodyAsksForAnother() {
        let state = SidecarPhoneReading(state: "unavailable", reason: "person_unknown", forgets: true).hostState
        #expect(state.wordsId == "sidecar_state_not_signed_in")
        #expect(state.action == nil)
    }

    @Test func anOutlineStandsOnlyWhileSomethingIsOnItsWay() {
        #expect(SidecarHostState.starting.isWorking)
        #expect(SidecarHostState.paused.isWorking)
        #expect(SidecarHostState.unenrolled(reason: "").isWorking)
        #expect(!SidecarHostState.unenrolled(reason: "session_ended").isWorking)
        #expect(!SidecarHostState.locked.isWorking)
        #expect(!SidecarHostState.revoked.isWorking)
    }
}

/// The shell before the sdk has answered, and what the app writes itself.
struct SidecarShellScreenTests {

    @Test func aClosedShellIsTheShippedAppsFourTabs() {
        let closed = SidecarShellScreen.closed
        #expect(!closed.isOpen)
        #expect(closed.tabs.map(\.id) == [.connect, .account, .leaderboard, .support])
        #expect(closed.tabs.allSatisfy { $0.badge == nil })
        #expect(closed.settingsGroups.isEmpty)
        #expect(!closed.isPreview)
        #expect(closed.bar == nil)
        #expect(!closed.has(.burner))
    }

    @Test func aBadgeIsItsCountWithAPlusWhereThereAreMore() {
        let locale = Locale(identifier: "en_US")
        #expect(SidecarShellScreen.badge(count: 3, over: false, locale: locale) == "3")
        #expect(SidecarShellScreen.badge(count: 99, over: true, locale: locale) == "99+")
    }
}
