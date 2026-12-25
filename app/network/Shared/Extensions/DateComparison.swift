// SPDX-License-Identifier: MPL-2.0
//
//  DateComparison.swift
//  URnetwork
//
//  The app's own <= and >= for Date, so that comparing two dates never calls
//  the operating system's copy.
//
//  Since the 27.2 SDK, Foundation declares both as @backDeployed(before: 27.2):
//  the compiler puts a version check at each comparison, and on 27.2 or later
//  it calls the system's function through a weak import. The betas of 27.2
//  answer that they are 27.2 and do not have the function yet, so the call
//  jumps to address 0 and the app crashes: on a Mac on a 27.2 beta every
//  connect crashed the app (TestFlight 2026.12.8 and 2026.12.13), at the
//  deadlines in VPNManager.
//
//  A module's own operator is preferred to an imported one with the same
//  signature, so this file covers every date comparison of the module that
//  compiles it, and Foundation's are never referenced. Each target of the
//  project compiles it: the app targets with their folder, the others by name
//  in the project file. The unit test target needs it as well, since a file
//  that imports both Foundation and the app would find two candidates.
//  Generic comparisons (max, a range's contains) go through Date's Comparable
//  conformance, which every release has.
//
//  test-date-comparison_test.go checks the imports of a binary built with this
//  file and the targets that compile it.

import Foundation

extension Date {

    static func <= (lhs: Date, rhs: Date) -> Bool {
        lhs.timeIntervalSinceReferenceDate <= rhs.timeIntervalSinceReferenceDate
    }

    static func >= (lhs: Date, rhs: Date) -> Bool {
        lhs.timeIntervalSinceReferenceDate >= rhs.timeIntervalSinceReferenceDate
    }
}
