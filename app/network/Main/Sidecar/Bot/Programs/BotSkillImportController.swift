//
//  BotSkillImportController.swift
//  URnetwork
//
//  One import (DESIGN-UI T57), its update (T58), what it can reach (T59), and
//  the act on it that is open, as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

struct BotSkillImportScreen: SidecarScreenValue {
    struct File: Identifiable {
        let id: String
        let isNew: Bool
        let isRemoved: Bool
    }

    struct FileGroup: Identifiable {
        /// "setup", "hooks", "server" or "file"
        let id: String
        let files: [File]
    }

    struct Change {
        /// an SdkSidecarSkillField* or SdkSidecarSkillChange* value
        let id: String
        let before: String
        let after: String
    }

    struct Commit {
        let commit: String
        let date: String
        let author: String
        let message: String
    }

    struct Update {
        let after: BotSkillPreview
        let changes: [Change]
        let itemsOn: [String]
        let itemsOff: [String]
        /// those that changed
        let licences: [BotSkillLicence]
        let commits: [Commit]
        /// those that can run by themselves first
        let groups: [FileGroup]
    }

    /// What the act that is open will do.
    struct Terms {
        let pull: BotSkillPull?
        // of a raise
        let spentNanoUsd: Int64
        let limitNanoUsd: Int64
        let newLimitNanoUsd: Int64
        let warning: BotSkillWarning?
        let update: Update?
    }

    /// One file of an update, opened from it.
    struct FileChange {
        let file: File
        let isLoading: Bool
        let isUnread: Bool
        let isBinary: Bool
        let lines: [BotDiffLine]
        let addedCount: Int
        let removedCount: Int
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var item: BotSkillImport?
    /// nil where it could not be read
    var reach: DisclosureText?
    var isRemoved = false
    /// an SdkSidecarSkillAct* value, "" for none open
    var actId = ""
    var limitText = ""
    var isLimitFit = false
    var terms: Terms?
    var review = BotReview()
    var change: FileChange?
    /// the act that was made, "" for none, and whether it waits for an approval
    var resultId = ""
    var isResultPending = false
    // its session is opened, could not be, or stands with this agent
    var isTalking = false
    var hasTalkFailed = false
    var talkAgentId = ""

    var isUpdating: Bool { actId == SdkSidecarSkillActUpdate }
}

final class BotSkillImportController: SidecarScreenController {
    private let skill: SdkSidecarSkillImportViewController

    init?(_ source: SidecarSource, id: String) {
        guard let skill = source.sidecar.openSkillImportViewController(source.api, name: id) else { return nil }
        self.skill = skill
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = skill.add(BotSkillImportChanges(changed))
        return { sub?.close() }
    }

    func start() { skill.start() }
    func stop() { skill.stop() }
    func close() { skill.close() }

    func read(after held: BotSkillImportScreen?) -> BotSkillImportScreen? {
        guard let snapshot = skill.getSnapshot() else { return nil }
        return BotSkillImportScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            item: snapshot.import.map(BotSkillImport.init),
            reach: snapshot.reach.map(DisclosureText.init),
            isRemoved: snapshot.isRemoved,
            actId: snapshot.act,
            limitText: snapshot.limitText,
            isLimitFit: snapshot.limitFits,
            terms: snapshot.terms.map(BotSkillImportScreen.Terms.init),
            review: BotReview(snapshot.review),
            change: snapshot.file.flatMap { change in
                change.file.map {
                    .init(
                        file: BotSkillImportScreen.File($0), isLoading: change.loading, isUnread: change.failed,
                        isBinary: change.binary, lines: change.lines.map(BotDiffLine.all) ?? [],
                        addedCount: change.addedCount, removedCount: change.removedCount
                    )
                }
            },
            resultId: snapshot.result?.act ?? "",
            isResultPending: snapshot.result?.isPending ?? false,
            isTalking: snapshot.talking,
            hasTalkFailed: snapshot.talkFailed,
            talkAgentId: snapshot.talkAgentId
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { skill.refresh() }
    /// Opens an act, an SdkSidecarSkillAct* value, with the branch of a pull
    /// request. It does nothing before it is confirmed.
    func ask(_ actId: String, branchId: String = "") { skill.ask(actId, key: branchId) }
    func closeAct() { skill.closeAct() }
    func setLimit(_ text: String) { skill.setLimit(text) }
    func review() { skill.review() }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        skill.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func confirm(_ reviewVersion: Int64) { skill.confirm(reviewVersion) }
    func openFile(_ review: BotReview, _ id: String) { skill.openFile(review.version, key: id) }
    func closeFile() { skill.closeFile() }
    func talk() { skill.talk() }
    func closeTalk() { skill.closeTalk() }
}

private final class BotSkillImportChanges: NSObject, SdkSidecarSkillImportListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func skillImportChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

private extension BotSkillImportScreen.File {
    init(_ file: SdkSidecarSkillFile) {
        self.init(id: file.key, isNew: file.isNew, isRemoved: file.isRemoved)
    }
}

private extension BotSkillImportScreen.Terms {
    init(_ terms: SdkSidecarSkillTerms) {
        self.init(
            pull: terms.pull.map(BotSkillPull.init),
            spentNanoUsd: terms.spentNanoUsd,
            limitNanoUsd: terms.limitNanoUsd,
            newLimitNanoUsd: terms.newLimitNanoUsd,
            warning: terms.warning.map(BotSkillWarning.init),
            update: terms.update.flatMap(BotSkillImportScreen.Update.init)
        )
    }
}

private extension BotSkillImportScreen.Update {
    init?(_ update: SdkSidecarSkillUpdate) {
        guard let after = update.after.flatMap(BotSkillPreview.init) else { return nil }
        self.init(
            after: after,
            changes: sidecarValues(update.changes?.len(), { update.changes?.get($0) }) {
                .init(id: $0.key, before: $0.before, after: $0.after)
            },
            itemsOn: update.itemsOn.map(sidecarStrings) ?? [],
            itemsOff: update.itemsOff.map(sidecarStrings) ?? [],
            licences: BotSkillLicence.all(update.licences),
            commits: sidecarValues(update.commits?.len(), { update.commits?.get($0) }) {
                .init(commit: $0.commit, date: $0.date, author: $0.author, message: $0.message)
            },
            groups: sidecarValues(update.files?.len(), { update.files?.get($0) }) { group in
                .init(
                    id: group.area,
                    files: sidecarValues(group.files?.len(), { group.files?.get($0) }) {
                        BotSkillImportScreen.File($0)
                    }
                )
            }
        )
    }
}
