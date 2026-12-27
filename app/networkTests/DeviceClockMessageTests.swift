//
//  DeviceClockMessageTests.swift
//  networkTests
//
//  The device clock message (sdk device_clock.go, DeviceClockWrongOnStall):
//  when it shows and how, and its words. No device, no network.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// When the message shows, from the sdk's window reports and the connection.
struct DeviceClockMessageStateTests {

    private let aheadThreeHours = WindowReport(
        stallReason: "device-clock-wrong",
        deviceClockWrong: true,
        deviceClockSkewMillis: 3 * 60 * 60 * 1000
    )

    @Test func aTurnToDeviceClockWrongShowsItProminently() {
        var state = DeviceClockMessageState()
        state.noteWindow(previousStallReason: "", report: WindowReport(stallReason: "evaluating"))
        #expect(state.style == nil)

        state.noteWindow(previousStallReason: "evaluating", report: aheadThreeHours)
        #expect(state.style == .prominent)
        #expect(state.skewMillis == 3 * 60 * 60 * 1000)
    }

    @Test func itShowsOncePerTurn() {
        var state = DeviceClockMessageState()
        state.noteWindow(previousStallReason: "evaluating", report: aheadThreeHours)
        state.dismiss()
        #expect(state.style == nil)
        // still so: no new turn, so it stays closed
        state.noteWindow(previousStallReason: "device-clock-wrong", report: aheadThreeHours)
        #expect(state.style == nil)
        // away and back: the next turn shows it again
        state.noteWindow(previousStallReason: "device-clock-wrong", report: WindowReport(stallReason: "evaluating", deviceClockWrong: true, deviceClockSkewMillis: 3 * 60 * 60 * 1000))
        state.noteWindow(previousStallReason: "evaluating", report: aheadThreeHours)
        #expect(state.style == .prominent)
    }

    @Test func itGoesWhenTheDiagnosisTurnsAway() {
        var state = DeviceClockMessageState()
        state.noteWindow(previousStallReason: "", report: aheadThreeHours)
        #expect(state.style == .prominent)
        state.noteWindow(previousStallReason: "device-clock-wrong", report: WindowReport(stallReason: "providers-unresponsive"))
        #expect(state.style == nil)
        // the end of the connection: an empty diagnosis
        state.noteWindow(previousStallReason: "", report: aheadThreeHours)
        state.noteWindow(previousStallReason: "device-clock-wrong", report: WindowReport())
        #expect(state.style == nil)
    }

    /// What the open sidecar measured stands above every tab, and Connect
    /// doesn't say it again.
    @Test func theLineAboveTheTabsTakesConnectsPlace() {
        var state = DeviceClockMessageState()
        state.noteWindow(previousStallReason: "", report: aheadThreeHours)
        state.noteConnection(connected: true)
        state.noteSidecar(skewMillis: -60_000)
        #expect(state.style == nil)
        #expect(state.sidecarSkewMillis == -60_000)
        state.noteSidecar(skewMillis: nil)
        #expect(state.style == .prominent)
    }

    @Test func aClockIsWrongOnlyOnAnAnswerThatSaysSo() {
        #expect(DeviceClockAnswer.skewMillis(#"{"v": 1, "wrong": false}"#) == nil)
        #expect(DeviceClockAnswer.skewMillis(#"{"v": 1, "wrong": true, "device_ahead_ms": -7200000}"#) == -7_200_000)
        #expect(DeviceClockAnswer.skewMillis(#"{"v": 1, "wrong": true}"#) == nil)
        #expect(DeviceClockAnswer.skewMillis(#"{"v": 2, "wrong": true, "device_ahead_ms": 7200000}"#) == nil)
        #expect(DeviceClockAnswer.skewMillis("") == nil)
    }

    @Test func connectedWithTheClockWrongShowsTheBanner() {
        var state = DeviceClockMessageState()
        let connectedWrong = WindowReport(stallReason: "", deviceClockWrong: true, deviceClockSkewMillis: -42 * 60 * 1000)
        state.noteWindow(previousStallReason: "", report: connectedWrong)
        // not connected: nothing
        #expect(state.style == nil)
        state.noteConnection(connected: true)
        #expect(state.style == .banner)
        #expect(state.skewMillis == -42 * 60 * 1000)
        // the clock set right
        state.noteWindow(previousStallReason: "", report: WindowReport())
        #expect(state.style == nil)
        // wrong again, then disconnected
        state.noteWindow(previousStallReason: "", report: connectedWrong)
        #expect(state.style == .banner)
        state.noteConnection(connected: false)
        #expect(state.style == nil)
    }

    @Test func theProminentMessageWinsOverTheBanner() {
        var state = DeviceClockMessageState()
        state.noteConnection(connected: true)
        state.noteWindow(previousStallReason: "evaluating", report: aheadThreeHours)
        #expect(state.style == .prominent)
        // closing it leaves the banner, while connected and still wrong
        state.dismiss()
        #expect(state.style == .banner)
    }

    // the sdk's other diagnoses raise nothing here
    @Test func otherDiagnosesShowNothing() {
        for stallReason in ["", "evaluating", "platform-unreachable", "providers-unresponsive", "rate-limited", "auth-failing"] {
            var state = DeviceClockMessageState()
            state.noteWindow(previousStallReason: "", report: WindowReport(stallReason: stallReason))
            #expect(state.style == nil, "\(stallReason)")
        }
    }
}

/// The shared message and the can't-reach prompt, as ConnectViewModel reports
/// to both: a turn to device-clock-wrong raises the clock message once per
/// turn and never the can't-reach prompt, so the region picker never opens.
@MainActor
struct DeviceClockMessageReportTests {

    private func report(_ stallReason: String) -> WindowReport {
        WindowReport(stallReason: stallReason, deviceClockWrong: true, deviceClockSkewMillis: 2 * 60 * 60 * 1000)
    }

    @Test func aTurnRaisesTheClockMessageOnceAndNoCantReachPrompt() {
        let message = DeviceClockMessage()
        let prompt = CantReachUrnetworkPrompt()

        #expect(message.report(previousStallReason: "evaluating", report("device-clock-wrong")))
        #expect(!prompt.reportStall(previousStallReason: "evaluating", stallReason: "device-clock-wrong"))
        #expect(message.state.style == .prominent)
        #expect(!prompt.visible)

        #expect(!message.report(previousStallReason: "device-clock-wrong", report("device-clock-wrong")))
        #expect(!prompt.reportStall(previousStallReason: "device-clock-wrong", stallReason: "device-clock-wrong"))
        #expect(!prompt.visible)

        // platform-unreachable after it is the can't-reach prompt's, not this
        #expect(!message.report(previousStallReason: "device-clock-wrong", report("platform-unreachable")))
        #expect(prompt.reportStall(previousStallReason: "device-clock-wrong", stallReason: "platform-unreachable"))
        #expect(message.state.style == nil)
        #expect(prompt.visible)
    }

    @Test func aWindowStatusReadsIntoAReport() {
        #expect(WindowReport(nil) == WindowReport())

        let windowStatus = SdkWindowStatus()
        windowStatus.stallReason = "device-clock-wrong"
        windowStatus.deviceClockWrong = true
        windowStatus.deviceClockSkewMillis = -90 * 60 * 1000
        #expect(WindowReport(windowStatus) == WindowReport(
            stallReason: "device-clock-wrong",
            deviceClockWrong: true,
            deviceClockSkewMillis: -90 * 60 * 1000
        ))
    }
}

/// The words: the platform's duration, "ahead" or "behind" by the sign.
struct DeviceClockMessageTextTests {

    private let english = Locale(identifier: "en")
    private let minute: Int64 = 60 * 1000
    private let hour: Int64 = 60 * 60 * 1000

    @Test func theDurationIsThePlatformsFullUnits() {
        #expect(DeviceClockMessageText.duration(skewMillis: 3 * hour + 7 * minute, locale: english) == "3 hours, 7 minutes")
        #expect(DeviceClockMessageText.duration(skewMillis: 6 * minute, locale: english) == "6 minutes")
        #expect(DeviceClockMessageText.duration(skewMillis: hour, locale: english) == "1 hour")
        #expect(DeviceClockMessageText.duration(skewMillis: 8 * hour, locale: english) == "8 hours")
        #expect(DeviceClockMessageText.duration(skewMillis: hour + 12 * minute, locale: english) == "1 hour, 12 minutes")
        // at most the two largest units that are not zero (owner 2026-12-19,
        // "Two largest units")
        #expect(DeviceClockMessageText.duration(skewMillis: 2 * 24 * hour + 5 * hour + 3 * minute, locale: english) == "2 days, 5 hours")
        #expect(DeviceClockMessageText.duration(skewMillis: 2 * 24 * hour + 3 * minute, locale: english) == "2 days, 3 minutes")
    }

    @Test func theTwoUnitsShowAsTheyAreNeverRoundedUp() {
        // the formatter alone rounds the last unit it shows: "1 day, 24 hours"
        #expect(DeviceClockMessageText.duration(skewMillis: 24 * hour + 23 * hour + 45 * minute, locale: english) == "1 day, 23 hours")
        #expect(DeviceClockMessageText.duration(skewMillis: 2 * hour + 59 * minute, locale: english) == "2 hours, 59 minutes")
    }

    @Test func theDurationIsTheMagnitude() {
        #expect(DeviceClockMessageText.duration(skewMillis: -(3 * hour + 7 * minute), locale: english) == "3 hours, 7 minutes")
        #expect(!DeviceClockMessageText.duration(skewMillis: Int64.min, locale: english).isEmpty)
    }

    @Test func aClockYearsOffReadsInYears() {
        // a clock reset to 1970 on a device whose clock battery ran out
        // 56 × 365 days is 55 years, 11 months and about two weeks in any
        // 56 years: the owner's example, not "55 years, 12 months"
        let years = DeviceClockMessageText.duration(skewMillis: -56 * 365 * 24 * hour, locale: english)
        #expect(years == "55 years, 11 months", "\(years)")
    }

    @Test func theDurationIsInTheGivenLanguage() {
        // the platform's German ("3 Stunden und 7 Minuten"); its list
        // punctuation is the OS's to choose
        let german = DeviceClockMessageText.duration(skewMillis: 3 * hour + 7 * minute, locale: Locale(identifier: "de"))
        #expect(german.contains("3 Stunden") && german.contains("7 Minuten"), "\(german)")
    }

    @Test func aheadOrBehindBySign() {
        #expect(DeviceClockMessageText.message(skewMillis: 3 * hour + 7 * minute, locale: english)
                == "This device's clock is 3 hours, 7 minutes ahead. Turn on setting the date and time automatically, then connect again.")
        #expect(DeviceClockMessageText.message(skewMillis: -(42 * minute), locale: english)
                == "This device's clock is 42 minutes behind. Turn on setting the date and time automatically, then connect again.")
    }
}
