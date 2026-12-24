//
//  IconPathDrawing.swift
//  URnetwork
//

import CoreGraphics

extension IconPath {
    var cgPath: CGPath {
        let path = CGMutablePath()
        for step in steps {
            switch step {
            case .move(let to): path.move(to: to)
            case .line(let to): path.addLine(to: to)
            case .curve(let first, let second, let to): path.addCurve(to: to, control1: first, control2: second)
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

extension BurnerWheel {
    /// Every head of the wheel, and how much of it shows, in the icon's units.
    /// They are filled with the even-odd rule, or the eyes close up.
    static func shapes(turn: Double, isTiny: Bool) -> [(path: CGPath, opacity: Double)] {
        zip(faces(turn: turn, isTiny: isTiny), Drawing.heads).flatMap { face, head in
            [(isTiny ? Drawing.dot : Drawing.ring, face.fadedOpacity), (head, face.litOpacity)].compactMap { path, opacity in
                guard 0 < opacity, let path else { return nil }
                var place = CGAffineTransform(translationX: face.center.x, y: face.center.y)
                    .scaledBy(x: face.radius, y: face.radius)
                return path.copy(using: &place).map { ($0, opacity) }
            }
        }
    }

    private enum Drawing {
        static let heads: [CGPath?] = BurnerWheel.heads.map(\.cgPath)
        static let ring: CGPath? = BurnerWheel.ring?.cgPath
        static let dot: CGPath? = CGPath(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2), transform: nil)
    }
}
