//
//  DeviceLinkReadingTests.swift
//  networkTests
//

import Testing
@testable import URnetwork

/// A reading of the device ends with the device's link to the extension.
struct DeviceLinkReadingTests {

    @Test func aReadingFromBeforeTheLinkWentIsGone() {
        var reading = DeviceLinkReading<String>()
        reading.report("held")
        #expect(reading.value == "held")

        let readsAsItGoes = reading.noteLink(connected: false)
        #expect(!readsAsItGoes)
        #expect(reading.value == nil)

        let readsAsItComes = reading.noteLink(connected: true)
        #expect(readsAsItComes)
        #expect(reading.value == nil)

        let applied = reading.noteRead("none", at: reading.revision)
        #expect(applied)
        #expect(reading.value == "none")
    }

    // it took the device's lock, and waited out a report
    @Test func aReadLosesToAReportSinceIt() {
        var reading = DeviceLinkReading<String>()
        let revision = reading.revision
        reading.report("none")
        let applied = reading.noteRead("held", at: revision)
        #expect(!applied)
        #expect(reading.value == "none")
    }

    @Test func aReadFromBeforeTheLinkWentOrCameIsDropped() {
        var reading = DeviceLinkReading<String>()
        let whileUp = reading.revision
        _ = reading.noteLink(connected: false)
        let whileDown = reading.revision
        let appliedDown = reading.noteRead("held", at: whileUp)
        #expect(!appliedDown)
        _ = reading.noteLink(connected: true)
        let appliedUp = reading.noteRead("held", at: whileDown)
        #expect(!appliedUp)
        #expect(reading.value == nil)
    }

    @Test func anotherAccountStartsWithNothing() {
        var reading = DeviceLinkReading<String>()
        reading.report("held")
        let revision = reading.revision
        reading.forget()
        let applied = reading.noteRead("held", at: revision)
        #expect(!applied)
        #expect(reading.value == nil)
    }
}
