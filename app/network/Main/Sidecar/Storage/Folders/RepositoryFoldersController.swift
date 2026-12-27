//
//  RepositoryFoldersController.swift
//  URnetwork
//
//  A repository's rules for folders, as the sdk's controller has them
//  (sidecar_repository_folders_view_controller.go).
//

import Foundation
import URnetworkSdk

struct RepositoryFoldersScreen: SidecarScreenValue {
    /// Whom a rule, a question or a notice is about.
    struct Who: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarFoldersWho*
        let kindId: String
        /// what somebody named it, "" for one without a name
        var name = ""
        /// a built-in role's, "" for any other
        var roleId = ""
        var peopleCount: Int64 = 0
        var deviceCount: Int64 = 0
        var isOwn = false
        var canChangeRules = false
        var isGone = false
    }

    struct Rule: Identifiable, Equatable {
        let id: String
        let who: Who
        var isEverywhere = false
        var folders: [String] = []
        var canChange = false
        var isChanging = false
    }

    struct Person: Identifiable, Equatable {
        let id: String
        let name: String
        var isOwn = false
        /// an SdkSidecarFoldersWrites*
        let writesId: String
        var folders: [String] = []
        /// an SdkSidecarFoldersWhy*
        var whyId = ""
        var deviceDiffers = false
    }

    /// Folders of the repository to look into.
    struct Browse: Equatable {
        /// "" for the repository's top
        let path: String
        /// an SdkSidecarRead*
        let readId: String
        let names: [String]
        let hasMore: Bool
    }

    /// Who may change files in one folder.
    struct Folder: Equatable {
        let path: String
        let isEverybody: Bool
        let writers: [Person]
        let partly: [Person]
        let rules: [Rule]
        let browse: Browse?
    }

    /// A rule being made or changed.
    struct Sheet: Equatable {
        let id: Int64
        let isNew: Bool
        let isSending: Bool
        var choices: [Who] = []
        var hasMoreChoices = false
        var who: Who?
        var folders: [String] = []
        var browse: Browse?
        /// an SdkSidecarFoldersPath*, "" for none
        var pathErrorId = ""
        /// SdkSidecarFoldersNote* values, in the order they stand
        var noteIds: [String] = []
        var canSave = false
        /// an SdkSidecarFoldersError*, "" for none
        var errorId = ""
    }

    struct Question: Equatable {
        let id: Int64
        /// an SdkSidecarFoldersAct*
        let actId: String
        var who: Who?
        var branchName = ""
    }

    struct Branch: Identifiable, Equatable {
        let id: String
        /// "" for the repository's files
        let name: String
        /// an SdkSidecarFoldersBranch*
        let stateId: String
        var personName = ""
        var deviceName = ""
        var path = ""
        var canReset = false
        /// an administrator of the repository sets it back, and not this person
        var isResetElsewhere = false
        var isResetting = false
    }

    /// What somebody did against the rules.
    struct Breach: Identifiable, Equatable {
        let id: String
        let path: String
        /// an SdkSidecarFoldersBreach*
        let kindId: String
        let personName: String
        let deviceName: String
        let at: Date?
    }

    struct Change: Identifiable, Equatable {
        let id: String
        let at: Date?
        let personName: String
        let deviceName: String
        /// these are the rules in force
        let isNow: Bool
        let isUnreadable: Bool
    }

    struct Notice: Equatable {
        /// an SdkSidecarFoldersAct*
        let actId: String
        /// an SdkSidecarFoldersError*, "" where it was done
        var errorId = ""
        var who: Who?
        var count: Int64 = 0
        var leftCount: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var name = ""
    /// an SdkSidecarFolders* of the rules: free, held, waiting or update
    var stateId = ""
    var canChange = false
    /// a rule can be added now
    var canStart = false
    /// SdkSidecarFoldersNote* values, in the order they stand
    var noteIds: [String] = []
    var offersRepository = false
    /// where this person may change files, nil while that isn't said
    var own: Person?
    var rules: [Rule] = []
    var othersWrite = false
    var canSetOthers = false
    var isSavingOthers = false
    var canLift = false
    /// an SdkSidecarFoldersRoles*, "" for nothing to say
    var roleChangeId = ""
    var isUpdatingRole = false
    var people: [Person] = []
    var hasMorePeople = false
    var folder: Folder?
    var branches: [Branch] = []
    var breaches: [Breach] = []
    var breachCount: Int64 = 0
    var canPutBack = false
    var isPuttingBack = false
    var changes: [Change] = []
    var sheet: Sheet?
    var question: Question?
    var notice: Notice?

    /// The rules can't be read here: the page says why, and nothing of them.
    var isClosed: Bool { stateId == SdkSidecarFoldersWaiting || stateId == SdkSidecarFoldersUpdate }
}

/// Nothing here changes a rule, a branch or a file but the person's own press on
/// its button.
final class RepositoryFoldersController: SidecarScreenController {
    private let folders: SdkSidecarRepositoryFoldersViewController
    private let key: String
    private let name: String

    init?(_ source: SidecarSource, key: String, name: String) {
        guard let folders = source.sidecar.openRepositoryFoldersViewController(source.api) else { return nil }
        self.folders = folders
        self.key = key
        self.name = name
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = folders.add(RepositoryFoldersChanges(changed))
        return { sub?.close() }
    }

    func start() {
        folders.openPage(key, name: name)
        folders.start()
    }
    func stop() { folders.stop() }
    func close() { folders.close() }

    func read(after held: RepositoryFoldersScreen?) -> RepositoryFoldersScreen? {
        folders.getSnapshot().map(RepositoryFoldersScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { folders.refresh() }
    func searchPeople(_ query: String) { folders.setPersonQuery(query) }
    func loadMorePeople() { folders.loadMorePeople() }
    func openFolder(_ path: String) { folders.openFolder(path) }
    func closeFolder() { folders.closeFolder() }

    func startRule() { folders.startRule() }
    func startRule(for path: String) { folders.startRule(for: path) }
    func edit(_ rule: RepositoryFoldersScreen.Rule) { folders.editRule(rule.id) }
    func searchWho(_ query: String, in sheet: RepositoryFoldersScreen.Sheet) { folders.setWhoQuery(sheet.id, query: query) }
    func loadMoreChoices(in sheet: RepositoryFoldersScreen.Sheet) { folders.loadMoreChoices(sheet.id) }
    /// nil to choose again
    func setWho(_ who: RepositoryFoldersScreen.Who?, in sheet: RepositoryFoldersScreen.Sheet) {
        folders.setWho(sheet.id, key: who?.id ?? "")
    }
    func browse(to path: String, in sheet: RepositoryFoldersScreen.Sheet) { folders.browse(to: sheet.id, path: path) }
    func add(_ folder: String, in sheet: RepositoryFoldersScreen.Sheet) { folders.addFolder(sheet.id, path: folder) }
    func remove(_ folder: String, in sheet: RepositoryFoldersScreen.Sheet) { folders.removeFolder(sheet.id, path: folder) }
    func save(_ sheet: RepositoryFoldersScreen.Sheet) { folders.saveRule(sheet.id) }
    func closeSheet() { folders.closeSheet() }

    // each of these asks first
    func askToRemove(_ rule: RepositoryFoldersScreen.Rule) { folders.askRemove(rule.id) }
    func askToLift() { folders.askLift() }
    func askOthersWrite(_ isOn: Bool) { folders.askOthersWrite(isOn) }
    func askToReset(_ branch: RepositoryFoldersScreen.Branch) { folders.askReset(branch.id) }
    /// The person's yes to the question that was drawn.
    func confirm(_ question: RepositoryFoldersScreen.Question) { folders.confirmQuestion(question.id) }
    func cancelQuestion() { folders.cancelQuestion() }

    func updateRoles() { folders.updateRoles() }
    /// The files as the rules left them: nothing that the rules allow is lost.
    func putBack() { folders.putBack() }
    func dismissNotice() { folders.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class RepositoryFoldersChanges: NSObject, SdkSidecarRepositoryFoldersListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func repositoryFoldersChanged() {
        changed()
    }
}

// MARK: from the sdk's values

extension RepositoryFoldersScreen {
    init(_ snapshot: SdkSidecarRepositoryFoldersSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        name = snapshot.name
        stateId = snapshot.stateId
        canChange = snapshot.canChange
        canStart = snapshot.canStart
        noteIds = snapshot.noteIds.map(sidecarStrings) ?? []
        offersRepository = snapshot.offersRepository
        own = snapshot.own.map(Person.init)
        rules = Self.rules(snapshot.rules)
        othersWrite = snapshot.othersWrite
        canSetOthers = snapshot.canSetOthers
        isSavingOthers = snapshot.isSavingOthers
        canLift = snapshot.canLift
        roleChangeId = snapshot.roleChangeId
        isUpdatingRole = snapshot.isUpdatingRole
        people = Self.people(snapshot.people)
        hasMorePeople = snapshot.morePeople
        folder = snapshot.folder.map {
            Folder(
                path: $0.path, isEverybody: $0.everybody, writers: Self.people($0.writers), partly: Self.people($0.partly),
                rules: Self.rules($0.rules), browse: $0.browse.map(Browse.init)
            )
        }
        branches = sidecarValues(snapshot.branches?.len(), { snapshot.branches?.get($0) }) {
            Branch(
                id: $0.key, name: $0.name, stateId: $0.stateId, personName: $0.personName, deviceName: $0.deviceName,
                path: $0.path, canReset: $0.canReset, isResetElsewhere: $0.resetElsewhere,
                isResetting: $0.isResetting
            )
        }
        breaches = sidecarValues(snapshot.breaches?.len(), { snapshot.breaches?.get($0) }) {
            Breach(
                id: $0.key, path: $0.path, kindId: $0.kindId, personName: $0.personName, deviceName: $0.deviceName,
                at: sidecarDate(millis: $0.atMillis)
            )
        }
        breachCount = snapshot.breachCount
        canPutBack = snapshot.canPutBack
        isPuttingBack = snapshot.isPuttingBack
        changes = sidecarValues(snapshot.changes?.len(), { snapshot.changes?.get($0) }) {
            Change(
                id: $0.key, at: sidecarDate(millis: $0.atMillis), personName: $0.personName, deviceName: $0.deviceName,
                isNow: $0.now, isUnreadable: $0.unreadable
            )
        }
        sheet = snapshot.sheet.map(Sheet.init)
        question = snapshot.question.map {
            Question(id: $0.id_, actId: $0.actId, who: $0.who.map(Who.init), branchName: $0.branchName)
        }
        notice = snapshot.notice.map {
            Notice(
                actId: $0.actId, errorId: $0.errorId, who: $0.who.map(Who.init), count: $0.count, leftCount: $0.leftCount
            )
        }
    }

    private static func rules(_ list: SdkSidecarFoldersRuleList?) -> [Rule] {
        sidecarValues(list?.len(), { list?.get($0) }) { rule in
            Rule(
                id: rule.key, who: rule.who.map(Who.init) ?? Who(id: "", kindId: ""), isEverywhere: rule.everywhere,
                folders: rule.folders.map(sidecarStrings) ?? [], canChange: rule.canChange, isChanging: rule.isChanging
            )
        }
    }

    private static func people(_ list: SdkSidecarFoldersPersonList?) -> [Person] {
        sidecarValues(list?.len(), { list?.get($0) }, Person.init)
    }
}

extension RepositoryFoldersScreen.Who {
    init(_ who: SdkSidecarFoldersWho) {
        self.init(
            id: who.key, kindId: who.kindId, name: who.name, roleId: who.roleId, peopleCount: who.peopleCount,
            deviceCount: who.deviceCount, isOwn: who.own, canChangeRules: who.canChangeRules, isGone: who.gone
        )
    }
}

extension RepositoryFoldersScreen.Person {
    init(_ person: SdkSidecarFoldersPerson) {
        self.init(
            id: person.key, name: person.name, isOwn: person.own, writesId: person.writesId,
            folders: person.folders.map(sidecarStrings) ?? [], whyId: person.whyId, deviceDiffers: person.deviceDiffers
        )
    }
}

extension RepositoryFoldersScreen.Browse {
    init(_ browse: SdkSidecarFoldersBrowse) {
        self.init(
            path: browse.path, readId: browse.readId, names: browse.names.map(sidecarStrings) ?? [], hasMore: browse.more
        )
    }

    /// The folder of this name in it, as the sdk writes a path.
    func path(of name: String) -> String { path.isEmpty ? name : path + "/" + name }
}

extension RepositoryFoldersScreen.Sheet {
    init(_ sheet: SdkSidecarFoldersSheet) {
        self.init(
            id: sheet.id_, isNew: sheet.isNew, isSending: sheet.stateId == SdkSidecarTeamStepSending,
            choices: sidecarValues(sheet.choices?.len(), { sheet.choices?.get($0) }, RepositoryFoldersScreen.Who.init),
            hasMoreChoices: sheet.moreChoices, who: sheet.who.map(RepositoryFoldersScreen.Who.init),
            folders: sheet.folders.map(sidecarStrings) ?? [], browse: sheet.browse.map(RepositoryFoldersScreen.Browse.init),
            pathErrorId: sheet.pathErrorId, noteIds: sheet.noteIds.map(sidecarStrings) ?? [], canSave: sheet.canSave,
            errorId: sheet.errorId
        )
    }
}

/// One folder up from a path, nil at the repository's top.
func repositoryFolderAbove(_ path: String) -> String? {
    guard !path.isEmpty else { return nil }
    return path.split(separator: "/").dropLast().joined(separator: "/")
}
