//
//  NetworkMenuRowsTests.swift
//  networkTests
//
//  The network's rows in the menu bar extra's menu: their words, and what a
//  click on each does (sidecar DESIGN-UI.md D1 to D4).
//

import Testing
import URnetworkSdk
@testable import URnetwork

struct NetworkMenuRowsTests {
    private func row(
        _ sectionId: String, _ kindId: String, _ lineId: String, _ change: (SdkNetworkMenuRow) -> Void = { _ in }
    ) -> SdkNetworkMenuRow {
        let row = SdkNetworkMenuRow()
        row.key = "key"
        row.sectionId = sectionId
        row.kindId = kindId
        row.lineId = lineId
        change(row)
        return row
    }

    private func leftOpen(_ lineId: String, _ change: (SdkNetworkMenuRow) -> Void = { _ in }) -> NetworkMenuRow? {
        NetworkMenuRow(row(SdkNetworkMenuSectionLeftOpen, SdkNetworkMenuRowOpen, lineId) {
            $0.screenId = SdkNetworkMenuScreenThreads
            change($0)
        })
    }

    @Test func aDeviceAndAListenerAreCopied() {
        let device = NetworkMenuRow(row(SdkNetworkMenuSectionDevices, SdkNetworkMenuRowCopy, SdkNetworkMenuLineDevice) {
            $0.name = "laptop"
            $0.detail = "macOS"
            $0.copyText = "an-address"
            $0.paired = true
        })
        #expect(device?.kind == .copy("an-address"))
        #expect(device?.label.contains("laptop — macOS") == true)
        #expect(device?.label.contains(sidecarText("network_menu_paired")) == true)
        let listener = NetworkMenuRow(row(SdkNetworkMenuSectionListeners, SdkNetworkMenuRowCopy, SdkNetworkMenuLineListener) {
            $0.name = "192.0.2.20:5432"
            $0.detail = "postgres"
            $0.badgeId = SdkNetworkMenuBadgeBlocked
            $0.rule = "grant"
            $0.copyText = "192.0.2.20:5432"
        })
        #expect(listener?.label.contains("192.0.2.20:5432 (postgres)") == true)
        #expect(listener?.label.contains("grant") == true)
    }

    @Test func aProgramSaysHowFarItIsAndThatItWaits() {
        let program = SdkNetworkMenuProgram()
        program.name = "a program"
        program.busy = SdkSidecarWorkActivityWorking
        program.progressKind = SdkSidecarWorkKindSteps
        program.progressFinished = 12
        program.progressTotal = 20
        let words = NetworkMenuWords.program(program)
        #expect(words.hasPrefix("● a program — "))
        #expect(words.contains("12") && words.contains("20"))
        #expect(!words.contains(sidecarText("programs_group_needs_you")))
        program.needsYouCount = 1
        #expect(NetworkMenuWords.program(program).contains(sidecarText("programs_group_needs_you")))
        let opened = NetworkMenuRow(row(SdkNetworkMenuSectionPrograms, SdkNetworkMenuRowOpen, SdkNetworkMenuLineProgram) {
            $0.program = program
            $0.screenId = SdkNetworkMenuScreenProgram
            $0.targetId = "a"
        })
        #expect(opened?.kind == .open(.bot([.programs, .programPage(.program("a"))])))
    }

    @Test func aProgramWithoutAPlanSaysWhatItDid() {
        let program = SdkNetworkMenuProgram()
        program.name = "a program"
        program.busy = SdkSidecarWorkActivityWorking
        program.progressKind = SdkSidecarWorkKindNoGoal
        #expect(NetworkMenuWords.program(program) == "● a program")
        program.progressOpen = 2
        let agents = sidecarText("program_status_agents_running", 2)
        #expect(NetworkMenuWords.program(program) == "● a program — \(agents)")
        let counts = SdkSidecarWorkCounts()
        counts.toolCalls = 41
        // files that nobody could count
        counts.filesRead = 12
        program.counts = counts
        let words = KitRules.facts([sidecarText("run_counts_tool_calls", 41), agents]) ?? ""
        #expect(NetworkMenuWords.program(program) == "● a program — \(words)")
    }

    /// The person may wipe the device on it (owner decision 1273).
    @Test func nothingIsLeftBehindOnlyInItsOwnLine() {
        let zero = sidecarText("bot_thr_zero")
        #expect(leftOpen(SdkNetworkMenuLineLeftOpenNone)?.label == zero)
        for lineId in [
            SdkNetworkMenuLineLeftOpen, SdkNetworkMenuLineLeftOpenKept, SdkNetworkMenuLineLeftOpenKeptUnread,
            SdkNetworkMenuLineLeftOpenLoading, SdkNetworkMenuLineLeftOpenUnavailable, "left_open_other", "a later one",
        ] {
            let row = leftOpen(lineId)
            #expect(row?.label.isEmpty == false, "\(lineId)")
            #expect(row?.label.contains(zero) == false, "\(lineId)")
            #expect(row?.kind == .open(.bot([.everythingLeftOpen])), "\(lineId)")
        }
        #expect(leftOpen("a later one")?.label == sidecarText("bot_thr_title"))
    }

    @Test func unsavedWorkStandsBesideTheCounts() {
        let row = leftOpen(SdkNetworkMenuLineLeftOpen) {
            $0.questionCount = 2
            $0.keptId = SdkSidecarLeftOpenKeptWork
        }
        #expect(row?.label.contains(sidecarText("kept_title")) == true)
        #expect(row?.label.contains(sidecarText("bot_thr_questions", 2)) == true)
    }

    @Test func aLineThisBuildDoesNotKnowIsNotDrawn() {
        #expect(NetworkMenuRow(row(SdkNetworkMenuSectionTop, SdkNetworkMenuRowLabel, "a later one")) == nil)
        #expect(NetworkMenuRow(row(SdkNetworkMenuSectionDevices, SdkNetworkMenuRowSeparator, ""))?.kind == .separator)
        // and a page that it doesn't have is opened by nothing
        let more = NetworkMenuRow(row(SdkNetworkMenuSectionPrograms, SdkNetworkMenuRowOpen, SdkNetworkMenuLineMore) {
            $0.count = 3
            $0.screenId = "a later one"
        })
        #expect(more?.kind == .label)
    }
}
