//
//  IconPath.swift
//  URnetwork
//

import Foundation

/// The path of an icon's drawing as its SVG has it, in lines and curves, y
/// down. It reads the commands that our drawings use: M C H V Z a A h v.
struct IconPath: Equatable {
    enum Step: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
        case close
    }

    private(set) var steps: [Step] = []

    /// nil for a path with another command, or with too few numbers.
    init?(_ text: String) {
        var reader = Reader(text)
        var at = CGPoint.zero
        var start = CGPoint.zero
        while let command = reader.command() {
            switch command {
            case "M":
                guard let to = reader.point() else { return nil }
                (at, start) = (to, to)
                steps.append(.move(to))
            case "H", "h":
                guard let x = reader.number() else { return nil }
                at.x = command == "h" ? at.x + x : x
                steps.append(.line(at))
            case "V", "v":
                guard let y = reader.number() else { return nil }
                at.y = command == "v" ? at.y + y : y
                steps.append(.line(at))
            case "C":
                guard let first = reader.point(), let second = reader.point(), let to = reader.point() else { return nil }
                at = to
                steps.append(.curve(first, second, to))
            case "A", "a":
                guard let radius = reader.number(), reader.number() == radius, reader.number() != nil,
                      let isLarge = reader.number(), let isClockwise = reader.number(), let end = reader.point()
                else { return nil }
                let to = command == "a" ? CGPoint(x: at.x + end.x, y: at.y + end.y) : end
                steps += Self.arc(from: at, to: to, radius: radius, isLarge: isLarge != 0, isClockwise: isClockwise != 0)
                at = to
            case "Z":
                at = start
                steps.append(.close)
            default:
                return nil
            }
        }
        guard reader.isAtEnd else { return nil }
    }

    /// A part of a circle, in curves of a quarter turn at most.
    private static func arc(
        from: CGPoint, to: CGPoint, radius: Double, isLarge: Bool, isClockwise: Bool
    ) -> [Step] {
        let half = CGPoint(x: (to.x - from.x) / 2, y: (to.y - from.y) / 2)
        let reach = hypot(half.x, half.y)
        guard 0 < reach else { return [] }
        // rounded numbers can put the ends a little too far apart
        let radius = max(radius, reach)
        let side = (isLarge == isClockwise ? -1.0 : 1.0) * (radius * radius - reach * reach).squareRoot() / reach
        let center = CGPoint(x: from.x + half.x - side * half.y, y: from.y + half.y + side * half.x)
        let first = atan2(from.y - center.y, from.x - center.x)
        var turn = atan2(to.y - center.y, to.x - center.x) - first
        if isClockwise, turn <= 0 {
            turn += 2 * .pi
        } else if !isClockwise, 0 <= turn {
            turn -= 2 * .pi
        }
        let count = Int((abs(turn) / (.pi / 2) - 1e-9).rounded(.up))
        let step = turn / Double(count)
        let pull = 4 / 3 * tan(step / 4) * radius
        return (0..<count).map { index in
            let a = first + Double(index) * step
            let b = a + step
            let start = CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
            let end = index == count - 1 ? to : CGPoint(x: center.x + radius * cos(b), y: center.y + radius * sin(b))
            return .curve(
                CGPoint(x: start.x - pull * sin(a), y: start.y + pull * cos(a)),
                CGPoint(x: end.x + pull * sin(b), y: end.y - pull * cos(b)),
                end
            )
        }
    }

    private struct Reader {
        private let text: [Character]
        private var index = 0

        init(_ text: String) {
            self.text = Array(text)
        }

        var isAtEnd: Bool { index == text.count }

        mutating func command() -> Character? {
            skipSpace()
            guard index < text.count, text[index].isLetter else { return nil }
            index += 1
            return text[index - 1]
        }

        /// A number ends where a space, a sign, a letter or a second point
        /// begins.
        mutating func number() -> Double? {
            skipSpace()
            let start = index
            var hasPoint = false
            while index < text.count {
                let character = text[index]
                if character == "." {
                    if hasPoint { break }
                    hasPoint = true
                } else if character == "-" {
                    if start < index { break }
                } else if !character.isNumber {
                    break
                }
                index += 1
            }
            return Double(String(text[start..<index]))
        }

        mutating func point() -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return CGPoint(x: x, y: y)
        }

        private mutating func skipSpace() {
            while index < text.count, text[index] == " " || text[index] == "," {
                index += 1
            }
        }
    }
}
