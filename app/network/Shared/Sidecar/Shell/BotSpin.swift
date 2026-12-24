//
//  BotSpin.swift
//  URnetwork
//

import Foundation

/// How Bot's spiral turns where the app draws the icon itself (DESIGN-ICON.md
/// 2): it gathers speed as work starts, and finishes its turn slowly as work
/// stops, so that its end always rests in the same place.
struct BotSpin: Equatable {
    struct Now: Equatable {
        /// clockwise, 0 at rest
        var degrees = 0.0
        var degreesPerSecond = 0.0
        /// 1 for the drawing with the faded ends, 0 for the one at rest
        var busy = 0.0

        /// One drawing is there in full before the other goes, or the icon
        /// would dip.
        var busyOpacity: Double { min(1, 2 * busy) }
        var stillOpacity: Double { min(1, 2 - 2 * busy) }
    }

    static let fullSpeed = 90.0
    private static let fadeSeconds = 0.6
    /// how fast it gathers speed, and loses it at the end of its turn
    private static let gain = 4.0
    private static let brake = 2.0
    private static let slowest = 8.0

    private(set) var isWorking = false
    private var since = 0.0
    private var from = Now()

    mutating func set(isWorking: Bool, at seconds: Double) {
        guard isWorking != self.isWorking else { return }
        from = now(at: seconds)
        since = seconds
        self.isWorking = isWorking
    }

    func now(at seconds: Double) -> Now {
        let passed = max(0, seconds - since)
        var now = from
        now.busy = min(1, max(0, from.busy + (isWorking ? passed : -passed) / Self.fadeSeconds))
        if isWorking {
            let lag = (Self.fullSpeed - from.degreesPerSecond) * exp(-Self.gain * passed)
            now.degreesPerSecond = Self.fullSpeed - lag
            now.degrees = from.degrees + Self.fullSpeed * passed
                - (Self.fullSpeed - from.degreesPerSecond - lag) / Self.gain
        } else {
            (now.degrees, now.degreesPerSecond) = home(after: passed)
        }
        now.degrees = now.degrees.truncatingRemainder(dividingBy: 360)
        return now
    }

    /// How long after work stopped it is at rest.
    var secondsToRest: Double {
        guard from.degrees != 0 else { return from.busy * Self.fadeSeconds }
        return max(from.busy * Self.fadeSeconds, steadySeconds + log((brakeDegrees + Self.end) / Self.end) / Self.brake)
    }

    // MARK: the way home, at one speed, then slower the nearer it is

    private static var end: Double { slowest / brake }
    private var homeSpeed: Double { max(from.degreesPerSecond, 0.3 * Self.fullSpeed) }
    /// what is left of the turn as it begins to brake
    private var brakeDegrees: Double { min(360 - from.degrees, (homeSpeed - Self.slowest) / Self.brake) }
    private var steadySeconds: Double { (360 - from.degrees - brakeDegrees) / homeSpeed }

    private func home(after seconds: Double) -> (Double, Double) {
        guard from.degrees != 0 else { return (0, 0) }
        if seconds < steadySeconds {
            return (from.degrees + homeSpeed * seconds, homeSpeed)
        }
        let left = (brakeDegrees + Self.end) * exp(-Self.brake * (seconds - steadySeconds)) - Self.end
        return 0 < left ? (360 - left, Self.brake * left + Self.slowest) : (0, 0)
    }
}
