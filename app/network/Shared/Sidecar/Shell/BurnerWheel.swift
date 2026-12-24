//
//  BurnerWheel.swift
//  URnetwork
//

import Foundation

/// Burner's wheel of six faces (DESIGN-ICON.md 3), in the icon's units: 32
/// across with 0,0 in the middle, y down.
enum BurnerWheel {
    static let faceCount = 6
    /// one face after another comes to the top: it moves for the first part of
    /// its time, then holds
    static let faceSeconds = 1.5
    static let moveSeconds = 0.55 * faceSeconds

    struct Face: Equatable {
        var center: CGPoint
        var radius: Double
        /// of the solid head with its own face, and of the ring or the dot
        var litOpacity: Double
        var fadedOpacity: Double
    }

    /// The faces that have gone by `seconds` after the wheel began to turn at
    /// `first`: a whole number while one holds.
    static func turn(from first: Double, after seconds: Double) -> Double {
        let faces = first + seconds / faceSeconds
        // a hair before a whole one is that one
        let whole = (faces + 1e-9).rounded(.down)
        return whole + ease(max(0, faces - whole) * faceSeconds / moveSeconds)
    }

    /// The seconds until a face holds at the top, 0 while one does.
    static func secondsToRest(after seconds: Double) -> Double {
        let into = seconds.truncatingRemainder(dividingBy: faceSeconds)
        return into == 0 || moveSeconds <= into ? 0 : moveSeconds - into
    }

    /// The faces' places in the order of `heads`, after `turn` of them have
    /// come to the top.
    static func faces(turn: Double, isTiny: Bool) -> [Face] {
        (0..<faceCount).map { index in
            let step = 2 * Double.pi / Double(faceCount)
            let angle = step * (Double(index) + turn)
            let near = ease(1 - acos(min(1, max(-1, cos(angle)))) / step)
            let radius = isTiny ? 2.5 + 3.7 * near : 3.45 + 1.75 * near
            let out = 9.6 + (isTiny ? 0.2 : 0.4) * near
            let lit = ease((near - 0.35) / 0.3)
            return Face(
                center: CGPoint(x: out * sin(angle), y: 1.1 - out * cos(angle)),
                radius: radius, litOpacity: lit, fadedOpacity: 0.8 * (1 - lit)
            )
        }
    }

    static func ease(_ value: Double) -> Double {
        let value = min(1, max(0, value))
        return value * value * (3 - 2 * value)
    }

    // MARK: the drawings, from design/icons/burner-faces.svg of urnetwork/sidecar:
    // a head of radius 1 round 0,0, filled with the even-odd rule

    /// Clockwise from the top.
    static let heads: [IconPath] = [
        // smile
        "M-1 0a1 1 0 1 0 2 0a1 1 0 1 0 -2 0ZM-0.54 -0.1a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.2 -0.1a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.489 0.296A0.605 0.605 0 0 1 -0.489 0.296A0.085 0.085 0 0 1 -0.352 0.196A0.435 0.435 0 0 0 0.352 0.196A0.085 0.085 0 0 1 0.489 0.296Z",
        // glasses
        "M-1 0a1 1 0 1 0 2 0a1 1 0 1 0 -2 0ZM-0.18 0.565H0.18A0.085 0.085 0 0 0 0.18 0.395H-0.18A0.085 0.085 0 0 0 -0.18 0.565ZM-0.64 -0.08a0.27 0.27 0 1 0 0.54 0a0.27 0.27 0 1 0 -0.54 0ZM0.1 -0.08a0.27 0.27 0 1 0 0.54 0a0.27 0.27 0 1 0 -0.54 0ZM-0.115 -0.17h0.23v0.13h-0.23Z",
        // parting
        "M-0.999 0.035C-.6 0 -.2 -0.16 .1 -0.42C.3 -0.16 .62 -0.02 0.999 0.035A1 1 0 1 1 -0.999 0.035ZM-0.54 0.12a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.2 0.12a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.325 0.507A0.505 0.505 0 0 1 -0.325 0.507A0.085 0.085 0 0 1 -0.215 0.377A0.335 0.335 0 0 0 0.215 0.377A0.085 0.085 0 0 1 0.325 0.507ZM-0.985 -0.174C-.6 -0.2 -.2 -0.36 .1 -0.62C.3 -0.36 .62 -0.22 0.985 -0.174A1 1 0 0 0 -0.985 -0.174Z",
        // moustache
        "M-1 0a1 1 0 1 0 2 0a1 1 0 1 0 -2 0ZM-0.54 -0.18a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.2 -0.18a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0 0.184C0.139 0.01 0.51 0.068 0.673 0.439C0.441 0.532 0.139 0.532 0 0.37C-0.139 0.532 -0.441 0.532 -0.673 0.439C-0.51 0.068 -0.139 0.01 0 0.184Z",
        // wink
        "M-1 0a1 1 0 1 0 2 0a1 1 0 1 0 -2 0ZM-0.54 -0.1a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.22 -0.015H0.5A0.085 0.085 0 0 0 0.5 -0.185H0.22A0.085 0.085 0 0 0 0.22 -0.015ZM0.573 0.261A0.605 0.605 0 0 1 -0.296 0.429A0.085 0.085 0 0 1 -0.196 0.292A0.435 0.435 0 0 0 0.429 0.171A0.085 0.085 0 0 1 0.573 0.261Z",
        // topknot
        "M-0.988 -0.156C-.5 -0.42 .5 -0.42 0.988 -0.156A1 1 0 1 1 -0.988 -0.156ZM-0.54 0.04a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.2 0.04a0.17 0.17 0 1 0 0.34 0a0.17 0.17 0 1 0 -0.34 0ZM0.338 0.435A0.505 0.505 0 0 1 -0.338 0.435A0.085 0.085 0 0 1 -0.224 0.309A0.335 0.335 0 0 0 0.224 0.309A0.085 0.085 0 0 1 0.338 0.435ZM-0.934 -0.358C-.5 -0.62 .5 -0.62 0.934 -0.358A1 1 0 0 0 0.203 -0.979A0.3 0.3 0 1 0 -0.203 -0.979A1 1 0 0 0 -0.934 -0.358Z",
    ].compactMap(IconPath.init)

    /// A face that isn't on top.
    static let ring = IconPath(
        "M-1 0a1 1 0 1 0 2 0a1 1 0 1 0 -2 0ZM-0.66 0a0.66 0.66 0 1 0 1.32 0a0.66 0.66 0 1 0 -1.32 0ZM-0.52 0a0.19 0.19 0 1 0 0.38 0a0.19 0.19 0 1 0 -0.38 0ZM0.14 0a0.19 0.19 0 1 0 0.38 0a0.19 0.19 0 1 0 -0.38 0Z"
    )
}

/// How the wheel turns where the app draws the icon itself: while mail moves
/// one face after another comes to the top, and the last one stays there.
struct BurnerSpin: Equatable {
    private(set) var isWorking = false
    private var since = 0.0
    private var from = 0.0

    mutating func set(isWorking: Bool, at seconds: Double) {
        guard isWorking != self.isWorking else { return }
        from = faces(at: seconds)
        if from.rounded(.down) + BurnerWheel.moveSeconds / BurnerWheel.faceSeconds <= from {
            // it holds already
            from = from.rounded(.up)
        }
        from = from.truncatingRemainder(dividingBy: Double(BurnerWheel.faceCount))
        since = seconds
        self.isWorking = isWorking
    }

    /// The turn that is drawn.
    func turn(at seconds: Double) -> Double {
        BurnerWheel.turn(from: 0, after: faces(at: seconds) * BurnerWheel.faceSeconds)
    }

    /// The turn it rests at, once work has stopped.
    var rest: Double { from.rounded(.up) }

    /// How long after work stopped it is there.
    var secondsToRest: Double { (rest - from) * BurnerWheel.faceSeconds }

    private func faces(at seconds: Double) -> Double {
        let faces = from + max(0, seconds - since) / BurnerWheel.faceSeconds
        return isWorking ? faces : min(rest, faces)
    }
}
