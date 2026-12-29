//
//  PrivacyController.swift
//  URnetwork
//
//  Settings > Privacy over the sdk's SidecarPrivacyViewController. No secret
//  is in what it gives, only its masked form.
//

import Foundation
import URnetworkSdk

struct PrivacyScreen: SidecarScreenValue {
    /// a secret that was found in a run
    struct Entry: Identifiable {
        let id: String
        /// its place among all of them, which a decision names: while a search
        /// narrows the list it isn't the place in `entries`
        let index: Int
        /// it waits for the person's decision
        let isQuestion: Bool
        /// the provider's format it is of, "" where that isn't known
        let kind: String
        let tail: String
        let maskedContext: String
        let place: String
        let run: String
        let decidedBy: String
        let decidedAt: Date?
        let foundAt: Date?
        let isKept: Bool
        let canKeep: Bool
        let canRedact: Bool
        let canRedactAll: Bool
        /// Redact is what the sdk advises
        let isRedactAdvised: Bool
        /// a redaction leaves commits as they are
        let leavesCommits: Bool
        let copies: [Copy]
    }

    /// Someone who was sent the value before it was redacted, or may have
    /// been.
    struct Copy: Equatable {
        let provider: String
        let model: String
        /// its evidence's: A1, A2, AP, none or local
        let label: String
        let at: Date?
        /// the secret should be changed where it is used
        let isExposed: Bool
    }

    /// a secret the person saved
    struct Saved: Identifiable {
        let id: String
        let index: Int
        let label: String
        let destination: String
        let savedAt: Date?
        let usedAt: Date?
        let canErase: Bool
    }

    /// What the redaction just made didn't reach (T39).
    struct Reach: Equatable {
        /// there are places no program can take it back from
        var isUnreached = false
        /// each who was sent it, once
        var copies: [Copy] = []
        /// the exports that hold it still
        var exportCount = 0
        /// nothing on record says that it was sent anywhere in the clear
        var hasNeverLeft = false
    }

    /// What redacting a text that the person selected would reach (T39).
    struct Preview {
        let version: Int64
        let placeCount: Int
        let runCount: Int
        let exportCount: Int
        /// where else it stands: the memory's notes, threads, other records
        var memoryCount = 0
        var threadCount = 0
        var otherCount = 0
        /// nothing on record says that it was sent anywhere in the clear
        var hasNeverLeft = false
        /// the counts are of all the history
        let isComplete: Bool
        /// those that have it in the name of a file
        let repositories: [String]
        let copies: [Copy]
        /// a redaction leaves commits as they are
        let leavesCommits: Bool
    }

    var version: Int64 = 0
    /// the one run it is of, "" for all of Privacy
    var run = ""
    /// nothing was read yet, so empty lists say nothing
    var isLoading = true
    var isBusy = true
    /// a part that couldn't be read leaves the other
    var areEntriesUnavailable = false
    var isSavedUnavailable = false
    var isDeviceOnly = false
    var isRewritePending = false
    var isRescanPending = false
    var isTeamDeliveryPending = false
    /// the redaction just made left commits as they are
    var leavesCommits = false
    var reach = Reach()
    /// entries of the Team's record that hold a value the person redacted, and
    /// those that are flagged to the person
    var teamNoticeCount = 0
    var teamFlagCount = 0
    /// the first of those, and how many follow once some of them are erased
    var teamFlags: [TeamFlag] = []
    var teamFlagMoreCount = 0
    /// questions first, then what was decided; both lists as far as `narrow`
    /// leaves them
    var entries: [Entry] = []
    var saved: [Saved] = []
    /// one of the two is long, so each has a page of its own
    var isSplit = false
    /// how many there are before a search
    var questionCount = 0
    var decidedCount = 0
    var keptCount = 0
    var savedCount = 0
    var preview: Preview?

    var entryCount: Int { questionCount + decidedCount + keptCount }
}

final class PrivacyController: SidecarScreenController {
    private let privacy: SdkSidecarPrivacyViewController
    /// Its acts wait for their answer. One runs at a time, and what comes of
    /// it is in the next snapshot: where one fails, both parts are unavailable
    /// until they are read again.
    private let acts = DispatchQueue(label: "network.ur.sidecar.privacy", qos: .userInitiated)

    init?(_ source: SidecarSource) {
        guard let privacy = source.sidecar.openPrivacyViewController() else { return nil }
        self.privacy = privacy
    }

    /// What was found in one run alone (T38), whose texts can be redacted.
    init?(_ source: SidecarSource, run: String) {
        guard let privacy = source.sidecar.openRunPrivacyViewController(run) else { return nil }
        self.privacy = privacy
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = privacy.add(PrivacyChanges(changed))
        return { sub?.close() }
    }

    func start() { privacy.start() }
    func stop() { privacy.stop() }
    func close() { privacy.close() }

    func read(after held: PrivacyScreen?) -> PrivacyScreen? {
        guard let snapshot = privacy.getSnapshot() else { return nil }
        return PrivacyScreen(
            version: snapshot.version,
            run: snapshot.run,
            isLoading: snapshot.loading,
            isBusy: snapshot.busy,
            areEntriesUnavailable: snapshot.listUnavailable,
            isSavedUnavailable: snapshot.savedUnavailable,
            isDeviceOnly: snapshot.deviceOnly,
            isRewritePending: snapshot.rewritePending,
            isRescanPending: snapshot.rescanPending,
            isTeamDeliveryPending: snapshot.teamDeliveryPending,
            leavesCommits: snapshot.noteId == SdkSidecarPrivacyNoteCommits,
            reach: .init(
                isUnreached: !snapshot.unreached.isEmpty,
                copies: PrivacyScreen.Copy.copies(snapshot.caveats),
                exportCount: snapshot.exportCount,
                hasNeverLeft: snapshot.neverLeft
            ),
            teamNoticeCount: snapshot.teamNoticeCount,
            teamFlagCount: snapshot.teamFlagCount,
            teamFlags: PrivacyScreen.teamFlags(snapshot.teamFlags),
            teamFlagMoreCount: snapshot.teamFlagMoreCount,
            entries: Self.rows(snapshot.entries).map { .init($0.row, at: $0.index) },
            saved: Self.rows(snapshot.saved).map {
                .init(
                    id: $0.row.key,
                    index: $0.index,
                    label: $0.row.label,
                    destination: $0.row.destination,
                    savedAt: sidecarDate(millis: $0.row.firstSeenMs),
                    usedAt: sidecarDate(millis: $0.row.lastUsedMs),
                    canErase: $0.row.canErase
                )
            },
            isSplit: snapshot.split,
            questionCount: snapshot.questions,
            decidedCount: snapshot.decidedCount,
            keptCount: snapshot.keptCount,
            savedCount: snapshot.savedCount,
            preview: snapshot.preview.map {
                .init(
                    version: snapshot.version,
                    placeCount: $0.placeCount,
                    runCount: $0.runCount,
                    exportCount: $0.exportCount,
                    memoryCount: $0.memoryCount,
                    threadCount: $0.threadCount,
                    otherCount: $0.otherCount,
                    hasNeverLeft: $0.neverLeft,
                    isComplete: $0.complete,
                    repositories: $0.fileRepositories.map(sidecarStrings) ?? [],
                    copies: PrivacyScreen.Copy.copies($0.caveats),
                    leavesCommits: $0.noteId == SdkSidecarPrivacyNoteCommits
                )
            }
        )
    }

    /// Each row with its own place among all of them, which is not its place
    /// here while a search narrows the list.
    static func rows(_ list: SdkSidecarPrivacyRowList?) -> [(index: Int, row: SdkSidecarPrivacyRow)] {
        (0..<(list?.len() ?? 0)).compactMap { place in list?.get(place).map { ($0.index, $0) } }
    }

    // MARK: what the person does. Each returns at once

    func refresh() {
        act { try $0.refresh() }
    }

    /// Shows only the rows with `text`, and of the entries only those of one
    /// section, "" for every one. It reads nothing.
    func narrow(text: String, sectionId: String) {
        privacy.setSearch(text)
        privacy.setSection(sectionId)
    }

    /// `version` is the reading's that showed the entry; the sdk refuses any
    /// other.
    func decide(_ entry: PrivacyScreen.Entry, keep: Bool, all: Bool = false, version: Int64) {
        act { try $0.decide(version, index: entry.index, keep: keep, all: all) }
    }

    func erase(_ secret: PrivacyScreen.Saved, version: Int64) {
        act { try $0.erase(version, index: secret.index) }
    }

    /// Counts what redacting this text would reach. `secret` ends with it.
    func preview(_ secret: PrivateBytes, version: Int64) {
        act { privacy in
            defer { secret.clear() }
            try privacy.preview(version, value: secret.data)
        }
    }

    /// Redacts what was previewed, or lets go of it.
    func confirm(_ preview: PrivacyScreen.Preview, isRedacted: Bool) {
        act { try $0.confirmPreview(preview.version, confirm: isRedacted) }
    }

    private func act(_ run: @escaping (SdkSidecarPrivacyViewController) throws -> Void) {
        let privacy = privacy
        acts.async {
            // the error's words are for nobody: the snapshot says what is left
            try? run(privacy)
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class PrivacyChanges: NSObject, SdkSidecarPrivacyListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func privacyChanged() {
        changed()
    }
}

private extension PrivacyScreen.Entry {
    init(_ row: SdkSidecarPrivacyRow, at index: Int) {
        id = row.key
        self.index = index
        isQuestion = row.sectionId == SdkSidecarPrivacySectionQuestions
        // another class names a rule of the app's own, which is no word for a
        // person
        kind = row.kindClass == "vendor" ? row.kind : ""
        tail = row.tail
        maskedContext = row.maskedContext
        place = row.place
        run = row.run
        decidedBy = row.decidedBy
        decidedAt = sidecarDate(millis: row.decidedMs)
        foundAt = sidecarDate(millis: row.firstSeenMs)
        isKept = row.kept
        canKeep = row.canKeep
        canRedact = row.canRedact
        canRedactAll = row.canRedactAll
        isRedactAdvised = row.recommended
        leavesCommits = row.noteId == SdkSidecarPrivacyNoteCommits
        copies = PrivacyScreen.Copy.copies(row.caveats)
    }
}

private extension PrivacyScreen.Copy {
    static func copies(_ list: SdkSidecarPrivacyCaveatList?) -> [PrivacyScreen.Copy] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                provider: $0.provider,
                model: $0.model,
                label: $0.label,
                at: sidecarDate(millis: $0.atMs),
                isExposed: $0.rotate || $0.possible
            )
        }
    }
}

// MARK: saving a private value

/// What the sheet that saves a secret draws. The value is never in it.
struct SecretSaveScreen: SidecarScreenValue {
    struct Place: Identifiable {
        let id: String
        /// the connected account's name, a person's words
        let label: String
        let address: String
        /// an SdkSidecarHumanInputAddress* reason to read it twice, "" for none
        let flagId: String
        let isChosen: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// empty: no connected service can have a secret saved for it
    var places: [Place] = []
    var name = ""
    /// an SdkSidecarSecretSaveName*, "" for none
    var nameErrorId = ""
    var nameCharacterCount = 0
    var canSave = false
    var isSaving = false
    var isSaved = false
    /// an SdkSidecarSecretSaveError*, "" for none
    var errorId = ""
}

/// One controller for one secret, closed with its sheet.
final class SecretSaveController: SidecarScreenController {
    private let saver: SdkSidecarSecretSaveViewController

    init?(_ source: SidecarSource) {
        guard let saver = source.sidecar.openSecretSaveViewController(source.api) else { return nil }
        self.saver = saver
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = saver.add(SecretSaveChanges(changed))
        return { sub?.close() }
    }

    func start() { saver.start() }
    func stop() { saver.stop() }
    func close() { saver.close() }

    func read(after held: SecretSaveScreen?) -> SecretSaveScreen? {
        guard let snapshot = saver.getSnapshot() else { return nil }
        return SecretSaveScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            places: sidecarValues(snapshot.places?.len(), { snapshot.places?.get($0) }) {
                .init(id: $0.key, label: $0.label, address: $0.address, flagId: $0.addressFlag, isChosen: $0.chosen)
            },
            name: snapshot.name,
            nameErrorId: snapshot.nameErrorId,
            nameCharacterCount: snapshot.nameCharacterCount,
            canSave: snapshot.canSave,
            isSaving: snapshot.saving,
            isSaved: snapshot.saved,
            errorId: snapshot.errorId
        )
    }

    func refresh() { saver.refresh() }
    func choose(_ place: SecretSaveScreen.Place) { saver.choose(place.id) }
    func setName(_ name: String) { saver.setName(name) }

    /// `secret` ends with this call.
    func save(_ secret: PrivateBytes) {
        defer { secret.clear() }
        saver.save(secret.data)
    }
}

/// The controller's listener, on an sdk thread.
private final class SecretSaveChanges: NSObject, SdkSidecarSecretSaveListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func secretSaveChanged() {
        changed()
    }
}
