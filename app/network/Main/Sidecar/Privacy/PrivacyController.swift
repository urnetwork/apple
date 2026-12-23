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
        /// its place in this very reading, which a decision names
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
        let copies: [Copy]
    }

    /// Someone who was sent the value before it was redacted, or may have
    /// been.
    struct Copy {
        let who: String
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

    var version: Int64 = 0
    var isBusy = true
    /// a part that couldn't be read leaves the other
    var areEntriesUnavailable = false
    var isSavedUnavailable = false
    var isDeviceOnly = false
    var isRewritePending = false
    var isRescanPending = false
    var isTeamDeliveryPending = false
    /// questions first, then what was decided
    var entries: [Entry] = []
    var saved: [Saved] = []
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

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = privacy.add(PrivacyChanges(changed))
        return { sub?.close() }
    }

    func start() { privacy.start() }
    func stop() { privacy.stop() }
    func close() { privacy.close() }

    func read(after held: PrivacyScreen?) -> PrivacyScreen? {
        guard let snapshot = privacy.getSnapshot() else { return nil }
        // before its first read it has nothing to say
        guard snapshot.version != 0 else { return PrivacyScreen() }
        return PrivacyScreen(
            version: snapshot.version,
            isBusy: snapshot.busy,
            areEntriesUnavailable: snapshot.listUnavailable,
            isSavedUnavailable: snapshot.savedUnavailable,
            isDeviceOnly: snapshot.deviceOnly,
            isRewritePending: snapshot.rewritePending,
            isRescanPending: snapshot.rescanPending,
            isTeamDeliveryPending: snapshot.teamDeliveryPending,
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
            }
        )
    }

    private static func rows(_ list: SdkSidecarPrivacyRowList?) -> [(index: Int, row: SdkSidecarPrivacyRow)] {
        (0..<(list?.len() ?? 0)).compactMap { index in list?.get(index).map { (index, $0) } }
    }

    // MARK: what the person does. Each returns at once

    func refresh() {
        act { try $0.refresh() }
    }

    /// `version` is the reading's that showed the entry; the sdk refuses any
    /// other.
    func decide(_ entry: PrivacyScreen.Entry, keep: Bool, all: Bool = false, version: Int64) {
        act { try $0.decide(version, index: entry.index, keep: keep, all: all) }
    }

    func erase(_ secret: PrivacyScreen.Saved, version: Int64) {
        act { try $0.erase(version, index: secret.index) }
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
        copies = sidecarValues(row.caveats?.len(), { row.caveats?.get($0) }) {
            .init(
                who: KitRules.facts([$0.provider, $0.model, $0.label]) ?? "",
                at: sidecarDate(millis: $0.atMs),
                isExposed: $0.rotate || $0.possible
            )
        }
    }
}
