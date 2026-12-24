//
//  TabIconLoop.swift
//  URnetwork
//

import Foundation

/// The pictures that iPhone's own tab bar plays while there is work, and when
/// the still icon may take their place again (DESIGN-ICON.md 6).
struct TabIconLoop: Equatable {
    static let picturesPerSecond = 30.0

    /// .bot or .burner
    let tab: MainNavigationTab
    /// how many faces had come to the top before it began
    var facesBefore = 0

    /// One turn of the spiral, or every face once.
    var seconds: Double { tab == .bot ? 4 : Double(BurnerWheel.faceCount) * BurnerWheel.faceSeconds }

    var pictureCount: Int { Int((seconds * Self.picturesPerSecond).rounded()) }

    /// The seconds until its picture is one that the still icon can follow.
    func secondsToRest(after played: Double) -> Double {
        guard tab == .bot else { return BurnerWheel.secondsToRest(after: played) }
        let into = played.truncatingRemainder(dividingBy: seconds)
        return into == 0 ? 0 : seconds - into
    }

    /// How many faces have come to the top once it rests, `played` seconds
    /// after its start, from the first one on.
    func faces(after played: Double) -> Int {
        guard tab == .burner else { return 0 }
        return Int(BurnerWheel.turn(from: Double(facesBefore), after: played).rounded()) % BurnerWheel.faceCount
    }
}
