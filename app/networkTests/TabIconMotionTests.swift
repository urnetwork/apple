//
//  TabIconMotionTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * How Bot's spiral and Burner's wheel turn, and where they rest
 * (DESIGN-ICON.md 2, 3 and 6).
 */
struct TabIconMotionTests {

    // MARK: Bot

    @Test func theSpiralGathersSpeed() {
        var spin = BotSpin()
        #expect(spin.now(at: 3) == BotSpin.Now())
        spin.set(isWorking: true, at: 10)
        #expect(spin.now(at: 10).degreesPerSecond == 0)
        #expect(abs(spin.now(at: 13).degreesPerSecond - BotSpin.fullSpeed) < 0.1)
        #expect(spin.now(at: 10.7).busy == 1)
    }

    @Test func theSpiralFinishesItsTurnAndRests() {
        for worked in [0.2, 1, 2.5, 4.3, 5, 61] {
            var spin = BotSpin()
            spin.set(isWorking: true, at: 0)
            var last = spin.now(at: worked).degrees
            spin.set(isWorking: false, at: worked)
            #expect(abs(spin.now(at: worked).degrees - last) < 1e-6)
            #expect(spin.secondsToRest < 14)
            var seconds = worked
            while seconds < worked + spin.secondsToRest {
                let now = spin.now(at: seconds)
                #expect(last <= now.degrees + 1e-6)
                last = now.degrees
                seconds += 0.02
            }
            #expect(355 < last)
            #expect(spin.now(at: worked + spin.secondsToRest + 0.001) == BotSpin.Now())
        }
    }

    @Test func workThatStartsAgainGoesOnFromThere() {
        var spin = BotSpin()
        spin.set(isWorking: true, at: 0)
        spin.set(isWorking: false, at: 2)
        let before = spin.now(at: 2.5)
        spin.set(isWorking: true, at: 2.5)
        #expect(abs(spin.now(at: 2.5).degrees - before.degrees) < 1e-6)
        #expect(before.degrees < spin.now(at: 2.6).degrees)
    }

    /// Or the icon would dip as one gives way to the other.
    @Test func oneOfTheTwoDrawingsIsAlwaysThereInFull() {
        for busy in stride(from: 0.0, through: 1, by: 0.1) {
            let now = BotSpin.Now(busy: busy)
            #expect(max(now.busyOpacity, now.stillOpacity) == 1)
        }
    }

    // MARK: Burner

    @Test func theDrawingsAreAllRead() {
        #expect(BurnerWheel.heads.count == BurnerWheel.faceCount)
        #expect(BurnerWheel.ring != nil)
        #expect(IconPath("M0 0Q1 1 2 2") == nil)
        #expect(IconPath("M0") == nil)
    }

    @Test func aPathIsReadAsItsDrawingHasIt() throws {
        let box = try #require(IconPath("M-.5 -0.25h1v.5H-0.5Z"))
        #expect(box.steps == [
            .move(CGPoint(x: -0.5, y: -0.25)), .line(CGPoint(x: 0.5, y: -0.25)), .line(CGPoint(x: 0.5, y: 0.25)),
            .line(CGPoint(x: -0.5, y: 0.25)), .close,
        ])
        // the upper half of a circle, then the lower one
        let circle = try #require(IconPath("M-1 0A1 1 0 0 1 1 0a1 1 0 0 1 -2 0Z"))
        let ends = circle.steps.compactMap { step -> CGPoint? in
            if case .curve(_, _, let end) = step { return end }
            return nil
        }
        for (end, wanted) in zip(ends, [(0, -1), (1, 0), (0, 1), (-1, 0)]) {
            #expect(abs(end.x - CGFloat(wanted.0)) < 1e-9 && abs(end.y - CGFloat(wanted.1)) < 1e-9)
        }
        #expect(ends.count == 4)
    }

    @Test func oneFaceIsOnTopWhileItHolds() {
        for turn in 0..<BurnerWheel.faceCount {
            let faces = BurnerWheel.faces(turn: Double(turn), isTiny: false)
            #expect(faces.filter { $0.litOpacity == 1 && $0.fadedOpacity == 0 }.count == 1)
            #expect(faces.filter { $0.litOpacity == 0 && $0.fadedOpacity == 0.8 }.count == BurnerWheel.faceCount - 1)
            let top = faces.min { $0.center.y < $1.center.y }
            #expect(top?.litOpacity == 1)
        }
    }

    @Test func aFaceMovesThenHolds() {
        #expect(BurnerWheel.turn(from: 0, after: 0) == 0)
        #expect(0 < BurnerWheel.turn(from: 0, after: 0.4) && BurnerWheel.turn(from: 0, after: 0.4) < 1)
        #expect(BurnerWheel.turn(from: 2, after: 1) == 3)
        #expect(BurnerWheel.turn(from: 2, after: 1.5) == 3)
        #expect(BurnerWheel.secondsToRest(after: 1) == 0)
        #expect(abs(BurnerWheel.secondsToRest(after: 1.6) - 0.725) < 1e-9)
    }

    /// One message that comes in brings one face to the top.
    @Test func shortWorkTurnsTheWheelByOneFace() {
        var spin = BurnerSpin()
        spin.set(isWorking: true, at: 0)
        spin.set(isWorking: false, at: 1)
        #expect(spin.rest == 1)
        #expect(spin.turn(at: 1) == 1 && spin.turn(at: 60) == 1)
        // the next one starts to move at once
        spin.set(isWorking: true, at: 60)
        #expect(1 < spin.turn(at: 60.4))
        spin.set(isWorking: false, at: 60.4)
        #expect(spin.rest == 2)
        #expect(spin.turn(at: 60.4 + spin.secondsToRest) == 2)
    }

    // MARK: iPhone's own bar

    @Test func theSpiralsLoopRestsAtItsStart() {
        let loop = TabIconLoop(tab: .bot)
        #expect(loop.pictureCount == 120)
        #expect(loop.secondsToRest(after: 1) == 3)
        #expect(loop.secondsToRest(after: 9) == 3)
        #expect(loop.faces(after: 9) == 0)
    }

    @Test func theWheelsLoopRestsAtAFace() {
        let loop = TabIconLoop(tab: .burner, facesBefore: 4)
        #expect(loop.pictureCount == 270)
        let rest = loop.secondsToRest(after: 1.6)
        #expect(loop.faces(after: 1.6 + rest) == 0)
        #expect(loop.faces(after: 1) == 5)
        // the loop's end is its start
        #expect(loop.faces(after: loop.seconds) == 4)
    }

    @Test func aFaceThatHoldsIsOnePicture() {
        let loop = TabIconLoop(tab: .burner)
        let turns = (0..<loop.pictureCount).map {
            BurnerWheel.turn(from: 0, after: Double($0) / TabIconLoop.picturesPerSecond)
        }
        #expect(Set(turns).count <= 156)
        for face in 0..<BurnerWheel.faceCount {
            #expect(turns[45 * face] == Double(face))
        }
    }
}
