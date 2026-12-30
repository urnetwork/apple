//
//  SkillsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Settings › Skills (DESIGN-UI T87): the library on this device, the person's
/// own skills, and the report of missing commands.
struct SkillsTests {
    typealias Library = SkillsScreen.Library

    private func text(_ words: String?) -> String { words ?? "" }

    // MARK: the library

    @Test func theLineHasTheNumberOnceItIsKnown() {
        let unknown = SkillsWords.line(Library(stateId: SdkSidecarSkillLibraryDeleted))
        #expect(unknown == sidecarText("skill_library_line_unknown"))
        #expect(!unknown.contains("0"))
        let known = SkillsWords.line(Library(stateId: SdkSidecarSkillLibraryHere, skillCount: 2233))
        #expect(known == sidecarText("skill_library_line", 2233))
        #expect(known.filter(\.isNumber) == "2233", "\(known)")
        #expect(!known.contains("%"), "\(known)")
    }

    @Test func eachPlaceHasItsWords() {
        #expect(SkillsWords.place(Library(stateId: SdkSidecarSkillLibraryHere)) == sidecarText("storage_on_this_device"))
        #expect(SkillsWords.place(Library(stateId: SdkSidecarSkillLibraryComing)) == sidecarText("skill_library_coming"))
        #expect(SkillsWords.place(Library(stateId: SdkSidecarSkillLibraryWaiting)) == sidecarText("skill_library_waiting"))
        #expect(SkillsWords.place(Library(stateId: SdkSidecarSkillLibraryDeleted)) == sidecarText("skill_library_not_here"))
        // before it is read, and one of a later sdk
        #expect(SkillsWords.place(Library()) == nil)
        #expect(SkillsWords.place(Library(stateId: "later")) == nil)
    }

    @Test func oneThatIsHereSaysItsDateAndSize() {
        let at = Date(timeIntervalSince1970: 1_772_444_460)
        let about = text(SkillsWords.about(
            Library(stateId: SdkSidecarSkillLibraryHere, skillCount: 3, madeAt: at, byteCount: 17_000_000)
        ))
        #expect(about.contains(at.formatted(date: .abbreviated, time: .omitted)), "\(about)")
        #expect(about.contains(sidecarSize(17_000_000)), "\(about)")
        #expect(SkillsWords.about(Library(stateId: SdkSidecarSkillLibraryDeleted)) == nil)
        #expect(SkillsWords.about(Library(stateId: SdkSidecarSkillLibraryComing)) == nil)
    }

    @Test func aDownloadThatFailedSaysSoAndWhy() {
        var library = Library(stateId: SdkSidecarSkillLibraryComing, problemText: "no answer", canDownloadNow: true)
        #expect(SkillsWords.place(library) == sidecarText("skill_library_failed_download"))
        #expect(SkillsWords.about(library) == "no answer")
        // the person's own next try is on its way, and what was before is over
        library.canDownloadNow = false
        library.isDownloadingNow = true
        #expect(SkillsWords.place(library) == sidecarText("skill_library_coming"))
        #expect(SkillsWords.about(library) == nil)
    }

    @Test func aDeviceThatKeepsNoneHasNoCardOfIt() {
        #expect(SkillsScreen().hasLibrary)
        #expect(!SkillsScreen(library: Library(stateId: SdkSidecarSkillLibraryNone)).hasLibrary)
    }

    // MARK: the person's own

    @Test func whyTheirOwnCannotBeReadStandsOverWhatWasRead() {
        let own = [SkillsScreen.Own(id: "deploy", name: "deploy"), .init(id: "review", name: "review")]
        #expect(SkillsScreen().ownLines.isEmpty)
        #expect(SkillsScreen(own: own).ownLines == own.map { .skill($0) })
        #expect(SkillsScreen(own: own, ownProblemText: "locked").ownLines == [.unread("locked")] + own.map { .skill($0) })
        // none was ever read, which isn't none of their own
        #expect(SkillsScreen(ownProblemText: "locked").ownLines == [.unread("locked")])
    }

    @Test func theOneReadIsSaidToBeOldOnce() {
        var screen = SkillsScreen(shown: KitShown(body: .content, stale: .offline))
        #expect(screen.ownShown.stale == .none)
        #expect(screen.ownShown.body == .content)
        screen.library.stateId = SdkSidecarSkillLibraryNone
        #expect(screen.ownShown.stale == .offline)
    }

    // MARK: the missing commands

    @Test func aReportIsNameByNameWithCounts() {
        let at = Date(timeIntervalSince1970: 1_772_444_460)
        let waiting = SkillsScreen.Report(
            commands: [.init(name: "gawk", count: 4), .init(name: "rsync", count: 1)], otherCount: 2
        )
        let lines = text(SkillsWords.commands(waiting)).components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0].contains("gawk") && lines[0].contains(4.formatted()))
        #expect(lines[1].contains("rsync") && lines[1].contains(1.formatted()))
        #expect(lines[2].contains(sidecarText("missing_commands_other")) && lines[2].contains(2.formatted()))
        #expect(SkillsWords.title(waiting) == sidecarText("missing_commands_waiting"))

        let sent = SkillsScreen.Report(sentAt: at, commands: [.init(name: "gawk", count: 1)])
        #expect(SkillsWords.title(sent).contains(at.formatted(date: .abbreviated, time: .omitted)))
        #expect(!text(SkillsWords.commands(sent)).contains(sidecarText("missing_commands_other")))
        #expect(SkillsScreen(waiting: waiting, sent: [sent]).reports == [waiting, sent])
        #expect(SkillsScreen(sent: [sent]).reports == [sent])
    }

    // MARK: what went wrong

    @Test func aProblemStandsWithWhatItIsAbout() {
        func screen(_ actId: String, _ skillId: String = "") -> SkillsScreen {
            SkillsScreen(problem: .init(actId: actId, skillId: skillId, errorId: SdkSidecarSkillLibraryErrorFailed))
        }
        let deploy = SkillsScreen.Own(id: "deploy", name: "deploy")
        for actId in [
            SdkSidecarSkillLibraryActSetOn, SdkSidecarSkillLibraryActDelete, SdkSidecarSkillLibraryActBringBack,
            SdkSidecarSkillLibraryActUpdate,
        ] {
            #expect(screen(actId).libraryProblem != nil)
            #expect(screen(actId).reportProblem == nil)
            #expect(screen(actId).problem(of: deploy) == nil)
        }
        #expect(screen(SdkSidecarSkillLibraryActSetReport).libraryProblem == nil)
        #expect(screen(SdkSidecarSkillLibraryActSetReport).reportProblem != nil)
        let removal = screen(SdkSidecarSkillLibraryActRemoveSkill, "deploy")
        #expect(removal.libraryProblem == nil && removal.reportProblem == nil)
        #expect(removal.problem(of: deploy) != nil)
        #expect(removal.problem(of: .init(id: "review", name: "review")) == nil)
    }

    @Test func eachReasonHasItsWords() {
        #expect(SkillsWords.problem("", "busy") == nil)
        #expect(SkillsWords.problem(nil) == nil)
        for (errorId, wordId) in [
            (SdkSidecarSkillLibraryErrorNotAllowed, "skill_library_error_agent"),
            (SdkSidecarSkillLibraryErrorGone, "bot_agent_gone"),
            (SdkSidecarStaleOffline, "compute_pay_offline"),
            (SdkSidecarViewNotBuilt, "sidecar_state_unavailable"),
            (SdkSidecarViewUpdateRequired, "ur_older_than_app"),
            (SdkSidecarVaultNotReady, "storage_being_set_up"),
        ] {
            // the core's words are only for a failure of no known kind
            #expect(SkillsWords.problem(errorId, "busy") == sidecarText(wordId))
        }
        for errorId in [SdkSidecarSkillLibraryErrorFailed, "later"] {
            #expect(SkillsWords.problem(errorId, "busy") == sidecarText("storage_act_refused") + "\nbusy")
            #expect(SkillsWords.problem(errorId, "") == sidecarText("storage_act_refused"))
        }
        for (actId, wordId) in [
            (SdkSidecarSkillLibraryActUpdate, "models_pull_failed"),
            (SdkSidecarSkillLibraryActRemoveSkill, "skills_own_remove_failed"),
            (SdkSidecarSkillLibraryActSetOn, "storage_act_refused"),
        ] {
            let failed = SkillsScreen.Problem(actId: actId, errorId: SdkSidecarSkillLibraryErrorFailed)
            #expect(SkillsWords.problem(failed) == sidecarText(wordId))
        }
    }

    // MARK: from the sdk's values

    private func report(_ sentAtMillis: Int64, _ names: [(String, Int)], other: Int) -> SdkSidecarMissingCommandsReport {
        let report = SdkSidecarMissingCommandsReport()
        report.sentAtMillis = sentAtMillis
        report.otherCount = other
        let commands = SdkSidecarMissingCommandList()
        for (name, count) in names {
            let command = SdkSidecarMissingCommand()
            command.name = name
            command.count = count
            commands?.add(command)
        }
        report.commands = commands
        return report
    }

    @Test func aSnapshotIsReadWhole() {
        let snapshot = SdkSidecarSkillLibrarySnapshot()
        snapshot.version = 4
        let read = SdkSidecarReadState()
        read.state = "content"
        snapshot.read = read
        snapshot.libraryStateId = SdkSidecarSkillLibraryHere
        snapshot.libraryOn = true
        snapshot.canSetLibraryOn = true
        snapshot.skillCount = 2233
        snapshot.madeAtMillis = 1_772_444_460_000
        snapshot.byteCount = 17
        snapshot.canDelete = true
        let own = SdkSidecarOwnSkillList()
        let deploy = SdkSidecarOwnSkill()
        deploy.key = "deploy"
        deploy.name = "deploy"
        deploy.removing = true
        own?.add(deploy)
        snapshot.ownSkills = own
        snapshot.ownProblemText = "locked"
        snapshot.reportOn = true
        snapshot.reportWaiting = report(0, [("gawk", 4)], other: 1)
        let sent = SdkSidecarMissingCommandsReportList()
        sent?.add(report(1_772_444_460_000, [("rsync", 2)], other: 0))
        snapshot.reportsSent = sent
        snapshot.errorActId = SdkSidecarSkillLibraryActRemoveSkill
        snapshot.errorKey = "deploy"
        snapshot.errorId = SdkSidecarSkillLibraryErrorFailed
        snapshot.errorText = "busy"

        let screen = SkillsScreen(snapshot)
        #expect(screen.version == 4)
        #expect(screen.shown.body == .content)
        #expect(screen.library.isOn && screen.library.canSetOn && screen.library.canDelete)
        #expect(!screen.library.canDownload && !screen.library.canDownloadNow)
        #expect(screen.library.skillCount == 2233 && screen.library.byteCount == 17)
        #expect(screen.library.madeAt == Date(timeIntervalSince1970: 1_772_444_460))
        #expect(screen.own == [.init(id: "deploy", name: "deploy", isRemoving: true)])
        #expect(screen.ownProblemText == "locked")
        // the report's read hasn't answered, and leaves the rest
        #expect(screen.reportShown.body == .skeleton)
        #expect(screen.isReportOn && !screen.canSetReportOn)
        #expect(screen.waiting == .init(commands: [.init(name: "gawk", count: 4)], otherCount: 1))
        #expect(screen.sent == [
            .init(sentAt: Date(timeIntervalSince1970: 1_772_444_460), commands: [.init(name: "rsync", count: 2)]),
        ])
        #expect(screen.problem == .init(
            actId: SdkSidecarSkillLibraryActRemoveSkill, skillId: "deploy",
            errorId: SdkSidecarSkillLibraryErrorFailed, text: "busy"
        ))
    }

    /// The usual first one: nobody wanted it yet, and the switch can be turned
    /// on all the same.
    @Test func aLibraryThatNobodyWantedYetCanBeDownloaded() {
        let snapshot = SdkSidecarSkillLibrarySnapshot()
        snapshot.libraryStateId = SdkSidecarSkillLibraryDeleted
        snapshot.canSetLibraryOn = true
        snapshot.canBringBack = true
        let library = SkillsScreen(snapshot).library
        #expect(!library.isOn && library.canSetOn)
        #expect(library.canDownload && !library.canDelete)
        #expect(SkillsScreen(snapshot).problem == nil)
    }

    @Test func settingsHasItsRow() {
        #expect(SidecarSettingsRow(rawValue: "skills")?.destination == .page(.sidecar(.agents(.skills))))
    }

    // MARK: an agent's session (T8)

    @Test func anAgentHasTheSwitchOnlyWhereItCanBeSet() {
        let snapshot = SdkSidecarAgentSnapshot()
        snapshot.skillLibraryOn = true
        #expect(BotAgentScreen(snapshot).skillLibrary == nil)
        snapshot.canSetSkillLibrary = true
        #expect(BotAgentScreen(snapshot).skillLibrary == .init(isOn: true))
        snapshot.skillLibraryOn = false
        snapshot.skillLibraryErrorId = SdkSidecarSkillLibraryErrorGone
        #expect(BotAgentScreen(snapshot).skillLibrary == .init(isOn: false, errorId: SdkSidecarSkillLibraryErrorGone))
        #expect(BotAgentScreen().skillLibrary == nil)
    }

    // MARK: the search of Featured skills (T54)

    @Test func theLibraryIsLeftOutWithoutASearchAndWhereItIsNotHere() {
        #expect(BotSkillsScreen().libraryShown == nil)
        #expect(BotSkillsScreen(librarySearch: KitShown(body: .unavailable)).libraryShown == nil)
        for body in [KitBody.skeleton, .content, .empty, .failed, .locked, .notAllowed] {
            #expect(BotSkillsScreen(librarySearch: KitShown(body: body)).libraryShown?.body == body)
        }
    }

    @Test func aSkillOfTheLibrarySaysWhereItIsFrom() {
        let skill = SdkSidecarLibrarySkill()
        skill.key = "stripe-count"
        skill.name = "stripe-count"
        skill.description = "Counts [stripes](https://a.example)."
        skill.repository = "github.com/a-example/stripes"
        skill.license = "MIT"
        skill.isOwned = true
        var shown = BotSkillsScreen.LibrarySkill(skill)
        #expect(shown.isOwned && !shown.isGetting)
        let lines = text(SkillsWords.about(shown)).components(separatedBy: "\n")
        #expect(lines.count == 2)
        // as it was written: it is drawn verbatim
        #expect(lines[0] == "Counts [stripes](https://a.example).")
        #expect(lines[1].contains("github.com/a-example/stripes") && lines[1].contains("MIT"))
        shown.errorId = SdkSidecarStaleOffline
        #expect(text(SkillsWords.about(shown)).hasSuffix(sidecarText("compute_pay_offline")))
        #expect(SkillsWords.about(.init(id: "a", name: "a", about: "", repository: "", licence: "")) == nil)
    }
}
