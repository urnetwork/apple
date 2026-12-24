//
//  BotRoomTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * How T1 shares its window: by the size of the text in it too, with two lines
 * of the transcript in view over what waits, whatever else has room.
 */
struct BotRoomTests {

    private func room(_ width: Double, _ height: Double, _ textScale: Double = 1) -> BotRoom {
        BotRoom(width: width, height: height, textScale: textScale)
    }

    @Test func aShortWindowFolds() {
        #expect(!room(390, 640).isFolded)
        #expect(room(390, 639).isFolded)
        #expect(!room(390, 480).isLow)
        #expect(room(390, 479).isLow)
    }

    @Test func aHighWindowWithLargeTextIsALowOne() {
        #expect(!room(390, 844).isFolded)
        #expect(room(390, 844, 2).isLow)
        // small text makes no window higher than it is
        #expect(room(390, 600, 0.8).isFolded)
    }

    /// On less than 360 the session's name would be two letters beside the
    /// pills, which then keep their own line.
    @Test func theHeadIsOneLineWhereThatHasRoomForBoth() {
        #expect(room(844, 390).isOneLine)
        #expect(room(360, 390).isOneLine)
        #expect(!room(359, 390).isOneLine)
        #expect(!room(700, 390, 2).isOneLine)
        #expect(!room(844, 800).isOneLine)
    }

    @Test func whatWaitsTakesHalfOfAHighWindow() {
        #expect(room(390, 800).sharing(head: 100, foot: 80, lines: 48, least: 120).cards == 400)
        // and less where the head and the foot are high
        #expect(room(390, 800).sharing(head: 250, foot: 200, lines: 48, least: 120).cards == 302)
    }

    /// In a low window the decision has all there is but for two lines of the
    /// transcript, and its buttons have the room even then.
    @Test func whatWaitsHasTheRoomOfALowWindow() {
        #expect(room(844, 390).sharing(head: 0, foot: 64, lines: 48, least: 120).cards == 278)
        #expect(room(844, 200, 2).sharing(head: 0, foot: 100, lines: 96, least: 150).cards == 150)
    }

    @Test func nobodyTakesAMessageWhereThePageCouldNotBeRead() {
        for body in [KitBody.failed, .locked, .unavailable, .notAllowed] {
            #expect(body.isRefused)
        }
        for body in [KitBody.skeleton, .content, .empty] {
            #expect(!body.isRefused)
        }
    }
}
