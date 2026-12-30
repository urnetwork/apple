//
//  SkillsController.swift
//  URnetwork
//
//  Settings › Skills over the sdk's SidecarSkillLibraryViewController: the
//  library of SkillHub on this device, the person's own skills, and the report
//  of the commands that ur bash is missing.
//

import Foundation
import URnetworkSdk

struct SkillsScreen: SidecarScreenValue {
    /// SkillHub's skills on this device.
    struct Library {
        /// an SdkSidecarSkillLibrary* state, "" before it is read
        var stateId = ""
        /// whether new sessions on this device use it
        var isOn = false
        var canSetOn = false
        /// of the one that is here, else 0
        var skillCount = 0
        var madeAt: Date?
        var byteCount: Int64 = 0
        /// why it isn't here yet, in the core's words, "" for no reason but time
        var problemText = ""
        /// what can be done about it, each with whether it is on its way
        var canDelete = false
        var isDeleting = false
        /// where it isn't on this device
        var canDownload = false
        var isAskedFor = false
        /// where it is held up
        var canDownloadNow = false
        var isDownloadingNow = false

        /// The last try to get it failed, and the person's own next one isn't on
        /// its way.
        var hasFailed: Bool {
            stateId == SdkSidecarSkillLibraryComing && !problemText.isEmpty && !isDownloadingNow
        }
    }

    /// One of the person's own, whose name is its author's.
    struct Own: Identifiable, Equatable {
        /// names it in what the person does
        let id: String
        let name: String
        var isRemoving = false
    }

    struct Command: Equatable {
        let name: String
        let count: Int
    }

    /// All that one report says.
    struct Report: Equatable {
        /// nil for the one that waits
        var sentAt: Date?
        let commands: [Command]
        /// how often one was missing whose name isn't public
        var otherCount = 0
    }

    /// The last thing that the person did and that went wrong.
    struct Problem: Equatable {
        /// an SdkSidecarSkillLibraryAct*
        let actId: String
        /// the skill that it was about, "" for any other act
        var skillId = ""
        let errorId: String
        /// the core's words
        var text = ""
    }

    var version: Int64 = 0
    /// of the library and the person's own
    var shown = KitShown.loading
    var library = Library()
    var own: [Own] = []
    /// why their own can't be read now, in the core's words, "" where they can:
    /// `own` is then what was read before
    var ownProblemText = ""
    var reportShown = KitShown.loading
    var isReportOn = false
    var canSetReportOn = false
    /// what goes out next, nil for nothing
    var waiting: Report?
    /// the newest first
    var sent: [Report] = []
    var problem: Problem?
}

extension SkillsScreen {
    /// A line of the card of the person's own skills.
    enum OwnLine: Identifiable, Equatable {
        /// why they can't be read now, over what was read before
        case unread(String)
        case skill(Own)

        var id: String {
            switch self {
            case .unread: return ""
            case .skill(let skill): return skill.id
            }
        }
    }

    /// False on a device that keeps no library.
    var hasLibrary: Bool { library.stateId != SdkSidecarSkillLibraryNone }

    /// None where they have no skills yet.
    var ownLines: [OwnLine] {
        (ownProblemText.isEmpty ? [] : [.unread(ownProblemText)]) + own.map(OwnLine.skill)
    }

    /// The library's read is that of the person's own too, and its card says
    /// once that it is old.
    var ownShown: KitShown {
        var shown = shown
        if hasLibrary {
            shown.stale = .none
        }
        return shown
    }

    /// The one that waits, then what was sent.
    var reports: [Report] { (waiting.map { [$0] } ?? []) + sent }

    // each stands with what it is about
    var libraryProblem: Problem? {
        problem.flatMap {
            [SdkSidecarSkillLibraryActRemoveSkill, SdkSidecarSkillLibraryActSetReport].contains($0.actId) ? nil : $0
        }
    }

    var reportProblem: Problem? { problem.flatMap { $0.actId == SdkSidecarSkillLibraryActSetReport ? $0 : nil } }

    func problem(of skill: Own) -> Problem? {
        problem.flatMap { $0.actId == SdkSidecarSkillLibraryActRemoveSkill && $0.skillId == skill.id ? $0 : nil }
    }
}

final class SkillsController: SidecarScreenController {
    private let skills: SdkSidecarSkillLibraryViewController

    init?(_ source: SidecarSource) {
        guard let skills = source.sidecar.openSkillLibraryViewController(source.api) else { return nil }
        self.skills = skills
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = skills.add(SkillsChanges(changed))
        return { sub?.close() }
    }

    func start() { skills.start() }
    func stop() { skills.stop() }
    func close() { skills.close() }

    func read(after held: SkillsScreen?) -> SkillsScreen? {
        guard let snapshot = skills.getSnapshot(), snapshot.version != held?.version else { return nil }
        return SkillsScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    func retry() { skills.refresh() }
    func clearProblem() { skills.clearError() }
    /// Turning it on brings the library to this device too.
    func setLibraryOn(_ isOn: Bool) { skills.setLibraryOn(isOn) }
    /// The library comes, the first time or after it was deleted.
    func download() { skills.bringLibraryBack() }
    /// One that is held up comes now, over any connection.
    func downloadNow() { skills.updateLibrary() }
    /// These two are done once the person said yes to them.
    func deleteLibrary() { skills.deleteLibrary() }
    func remove(_ skill: SkillsScreen.Own) { skills.removeOwnSkill(skill.id) }
    func setReportOn(_ isOn: Bool) { skills.setReportOn(isOn) }
}

/// The controller's listener, on an sdk thread.
private final class SkillsChanges: NSObject, SdkSidecarSkillLibraryListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func skillLibraryChanged() {
        changed()
    }
}

// MARK: from the sdk's values

extension SkillsScreen {
    init(_ snapshot: SdkSidecarSkillLibrarySnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        library = Library(
            stateId: snapshot.libraryStateId, isOn: snapshot.libraryOn, canSetOn: snapshot.canSetLibraryOn,
            skillCount: snapshot.skillCount, madeAt: sidecarDate(millis: snapshot.madeAtMillis),
            byteCount: snapshot.byteCount, problemText: snapshot.problemText,
            canDelete: snapshot.canDelete, isDeleting: snapshot.deleting,
            canDownload: snapshot.canBringBack, isAskedFor: snapshot.bringingBack,
            canDownloadNow: snapshot.canUpdate, isDownloadingNow: snapshot.updating
        )
        own = sidecarValues(snapshot.ownSkills?.len(), { snapshot.ownSkills?.get($0) }) {
            Own(id: $0.key, name: $0.name, isRemoving: $0.removing)
        }
        ownProblemText = snapshot.ownProblemText
        reportShown = KitShown(snapshot.reportRead)
        isReportOn = snapshot.reportOn
        canSetReportOn = snapshot.canSetReportOn
        waiting = snapshot.reportWaiting.map(Report.init)
        sent = sidecarValues(snapshot.reportsSent?.len(), { snapshot.reportsSent?.get($0) }, Report.init)
        if !snapshot.errorActId.isEmpty {
            problem = Problem(
                actId: snapshot.errorActId, skillId: snapshot.errorKey, errorId: snapshot.errorId,
                text: snapshot.errorText
            )
        }
    }
}

private extension SkillsScreen.Report {
    init(_ report: SdkSidecarMissingCommandsReport) {
        self.init(
            sentAt: sidecarDate(millis: report.sentAtMillis),
            commands: sidecarValues(report.commands?.len(), { report.commands?.get($0) }) {
                .init(name: $0.name, count: $0.count)
            },
            otherCount: report.otherCount
        )
    }
}
