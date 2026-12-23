//
//  StorageTimeLeft.swift
//  URnetwork
//

import Foundation

/// How long a move still takes, as a person says it: in whole minutes, and
/// past ninety of them in hours.
struct StorageTimeLeft: Equatable {
    let seconds: Int64
    let isInHours: Bool

    /// Nil while it isn't known.
    init?(millis: Int64) {
        guard 0 < millis else { return nil }
        let minutes = (millis + 59_999) / 60_000
        isInHours = 90 < minutes
        seconds = isInHours ? (minutes + 30) / 60 * 3600 : minutes * 60
    }

    var words: String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = isInHours ? [.hours] : [.minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated))
    }
}
