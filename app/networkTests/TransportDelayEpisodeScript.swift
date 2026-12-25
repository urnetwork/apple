//
//  TransportDelayEpisodeScript.swift
//  networkTests
//
//  A scripted slow episode the notice's tests step through: level 2 until the
//  dwell starts the notice (30 s), then 4 and 3 while it shows, so it updates
//  twice. Normal from 75 s: the policy shows the recovered state once its
//  minimum has passed (90 s) and ends the notice 3 s later.
//

import Foundation
@testable import URnetwork

enum TransportDelayEpisodeScript {

    /// Each reading holds from its offset into the episode until the next.
    static let script: [(offset: TimeInterval, reading: TransportDelayReading)] = [
        (0, reading(level: 2, upDelayMillis: 420, downDelayMillis: 1_100, upBitsPerSecond: 380_000, downBitsPerSecond: 820_000)),
        (40, reading(level: 4, upDelayMillis: 1_300, downDelayMillis: 2_900, upBitsPerSecond: 150_000, downBitsPerSecond: 280_000)),
        (55, reading(level: 3, upDelayMillis: 800, downDelayMillis: 1_900, upBitsPerSecond: 210_000, downBitsPerSecond: 450_000)),
    ]
    /// From here the reading is normal again.
    static let slowDuration: TimeInterval = 75
    /// The notice is gone by here: the dwell, its minimum and the recovered
    /// hold.
    static var duration: TimeInterval {
        TransportDelayActivityPolicy.dwellRequired
            + TransportDelayActivityPolicy.minimumShown
            + TransportDelayActivityPolicy.recoveredHold
    }

    /// The scripted reading `elapsed` seconds in, nil outside the slow part.
    static func reading(elapsed: TimeInterval) -> TransportDelayReading? {
        guard 0 <= elapsed, elapsed < slowDuration else {
            return nil
        }
        return script.last { $0.offset <= elapsed }?.reading
    }

    /// The first offset after `elapsed` where the reading changes, nil once
    /// the slow part is over.
    static func nextChange(after elapsed: TimeInterval) -> TimeInterval? {
        (script.map(\.offset) + [slowDuration]).first { elapsed < $0 }
    }

    /// Down is the worse direction, a level above up.
    private static func reading(
        level: Int,
        upDelayMillis: Int64,
        downDelayMillis: Int64,
        upBitsPerSecond: Int64,
        downBitsPerSecond: Int64
    ) -> TransportDelayReading {
        TransportDelayReading(
            upQuality: TransportDelayLevel.quality(level: level - 1),
            downQuality: TransportDelayLevel.quality(level: level),
            upBitsPerSecond: upBitsPerSecond,
            downBitsPerSecond: downBitsPerSecond,
            upDelayMillis: upDelayMillis,
            downDelayMillis: downDelayMillis
        )
    }
}
