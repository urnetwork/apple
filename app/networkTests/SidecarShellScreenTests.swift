//
//  SidecarShellScreenTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The shell before the sdk has answered, and what the app writes itself.
struct SidecarShellScreenTests {

    @Test func aClosedShellIsTheShippedAppsFourTabs() {
        let closed = SidecarShellScreen.closed
        #expect(!closed.isOpen)
        #expect(closed.tabs.map(\.id) == [.connect, .account, .leaderboard, .support])
        #expect(closed.tabs.allSatisfy { $0.badge == nil })
        #expect(closed.settingsGroups.isEmpty)
        #expect(closed.bar == nil)
        #expect(closed.warning == nil)
        #expect(!closed.updateRequired)
        #expect(!closed.has(.burner))
    }

    /// On a phone and a Mac alike.
    @Test func theRecoveryCodeIsAPageOverTheWindow() {
        var shell = SidecarShellScreen.closed
        shell.settingsGroups = [.init(id: "devices", rows: [.init(id: "recovery_code"), .init(id: "keep_running")])]
        #expect(SidecarSettingsRow.recoveryCode.destination == .entry(.setUp))
        #expect(shell.knownSettingsGroups.map { $0.rows.map(\.id) } == [["recovery_code"]])
    }

    /// Decision 1264: the line stands over what waits for the update. The VPN
    /// doesn't.
    @Test func theLineToUpdateStandsOverTheSidecarsTabs() {
        var shell = SidecarShellScreen.closed
        #expect(!shell.isUpdateRequired(over: .burner))
        shell.updateRequired = true
        let tabs: [MainNavigationTab] = [.burner, .bot, .account, .support, .connect, .leaderboard]
        #expect(tabs.filter(shell.isUpdateRequired) == [.burner, .bot, .account, .support])
        #expect(sidecarText("sidecar_update_required") != "sidecar_update_required")
    }

    /// So does the line that says the limit of connected devices.
    @Test func theDeviceLimitStandsOverTheSidecarsTabs() {
        var shell = SidecarShellScreen.closed
        #expect(shell.deviceLimit(over: .burner) == nil)
        shell.deviceLimit = LimitLine(plain: "plain", offer: "offer")
        let tabs: [MainNavigationTab] = [.burner, .bot, .account, .support, .connect, .leaderboard]
        #expect(tabs.filter { shell.deviceLimit(over: $0) != nil } == [.burner, .bot, .account, .support])
    }

    /// Its button leads to the app's page in the store, not to a review of it.
    @Test func theUpdateIsTheAppsPageInTheStore() {
        #expect(AccountOutsidePage.update.url?.path == "/app/id6741000606")
        #expect(AccountOutsidePage.update.url?.query == nil)
    }

    /// A dot has no number, and stands beside the word for work.
    @Test func anAgentThatWaitsPutsADotAtBot() {
        func tab(isWorking: Bool, needsYou: Bool) -> SidecarShellScreen.Tab {
            .init(id: .bot, screenId: "", isWorking: isWorking, needsYou: needsYou)
        }
        #expect(tab(isWorking: false, needsYou: true).barBadge == " ")
        #expect(tab(isWorking: true, needsYou: true).barBadge == " ")
        #expect(tab(isWorking: true, needsYou: false).barBadge == nil)
        #expect(tab(isWorking: false, needsYou: false).barBadge == nil)

        let working = sidecarText("program_status_working"), needsYou = sidecarText("programs_group_needs_you")
        let bot = MainNavigationTab.bot
        #expect(bot.spokenName(isWorking: false, needsYou: false) == nil)
        #expect(bot.spokenName(isWorking: false, needsYou: true) == "\(sidecarText("tab_bot")), \(needsYou)")
        #expect(bot.spokenName(isWorking: true, needsYou: false) == "\(sidecarText("tab_bot")), \(working)")
        #expect(bot.spokenName(isWorking: true, needsYou: true) == "\(sidecarText("tab_bot")), \(working), \(needsYou)")
    }

    @Test func aBadgeIsItsCountWithAPlusWhereThereAreMore() {
        let locale = Locale(identifier: "en_US")
        #expect(SidecarShellScreen.badge(count: 3, over: false, locale: locale) == "3")
        #expect(SidecarShellScreen.badge(count: 99, over: true, locale: locale) == "99+")
    }

    /// Each kind that the sdk names has a sentence, and none that it doesn't
    /// know a name for says one.
    @Test func eachKindOfTheMigrationBarSaysItself() {
        for id in ["waiting", "outside", "moving", "skipped", "countdown", "ends"] {
            guard let kind = SidecarMigrationBar.Kind(rawValue: id) else {
                Issue.record("no kind \(id)")
                continue
            }
            let bar = SidecarMigrationBar(
                kind: kind, repoCount: 2, byteCount: 1, holderName: "phone", destinationName: "nas",
                skippedRepoNames: ["first", "second"], daysLeft: 3
            )
            #expect(bar.words.count == 1)
            #expect(bar.words.first?.isEmpty == false)
        }
        // an offer of the plan's storage says the sdk's line, with its button on the device that has it alone
        var ready = StorageLine(wordId: "storage_ready")
        ready.byteCount = 41_000_000_000
        ready.name = "nas"
        #expect(SidecarMigrationBar.Kind(rawValue: "offer") == .offer)
        let offer = SidecarMigrationBar(
            kind: .offer, lines: [ready], action: .move, screenId: SdkSidecarShellScreenStorageMove
        )
        #expect(offer.words.count == 1)
        #expect(offer.words.first?.contains("nas") == true)
        #expect(offer.words.first?.contains(sidecarSize(41_000_000_000)) == true)
        #expect(offer.actionLabel == sidecarText("migration_bar_move"))
        #expect(offer.page == .sidecar(.storage(.moveTo(.pro))))
        #expect(SidecarMigrationBar(kind: .offer, lines: [ready]).actionLabel == nil)
        let waiting = SidecarMigrationBar(kind: .waiting, action: .move, screenId: SdkSidecarShellScreenStorageMove)
        #expect(waiting.page == .sidecar(.storage(.move)))
        let ends = SidecarMigrationBar(kind: .ends, daysLeft: 3).words, day = RelativeDateTimeFormatter()
            .localizedString(from: DateComponents(day: 3))
        #expect(ends == [sidecarText("migration_bar_ends", day)])
        let skipped = SidecarMigrationBar(kind: .skipped, holderName: "phone", skippedRepoNames: ["first", "second"])
        #expect(skipped.words.first?.contains("second") == true)
    }
}
