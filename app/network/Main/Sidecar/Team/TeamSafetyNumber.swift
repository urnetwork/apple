//
//  TeamSafetyNumber.swift
//  URnetwork
//
//  A waiting device's safety number as both devices show it (DESIGN-UI TM3).
//

import Foundation

enum TeamSafetyNumber {
    private static let groupsPerLine = 4

    /// Three lines of four groups for the twelve it has.
    static func lines(of groups: [String]) -> String {
        stride(from: 0, to: groups.count, by: groupsPerLine)
            .map { groups[$0..<min($0 + groupsPerLine, groups.count)].joined(separator: " ") }
            .joined(separator: "\n")
    }
}
