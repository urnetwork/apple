//
//  MailSpamController.swift
//  URnetwork
//
//  What looks for spam in new mail, and who is told of it, as plain values
//  (DESIGN-UI B18; sdk, sidecar_mail_spam_view_controller.go).
//

import Foundation
import URnetworkSdk

struct MailSpamScreen: SidecarScreenValue {
    /// The filter alone, this device's model, or one that somebody runs.
    struct Choice: Identifiable, Equatable {
        let id: String
        /// what it is chosen by
        let choiceId: String
        /// an SdkSidecarMailSpamKind*
        let kindId: String
        let modelName: String
        let providerName: String
        let tierId: String
        let isChosen: Bool
        let canChoose: Bool
        let isWorking: Bool
        /// why it doesn't answer on this device, "" where it does
        let notHereId: String
        let canGetModel: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var choices: [Choice] = []
    /// the chosen model as a person reads it, "" for the filter alone
    var chosenName = ""
    /// the one that was asked for last and why it wasn't chosen, "" for none
    var refusedChoiceId = ""
    var refusedId = ""
    /// what has to be accepted first
    var disclosureId = ""
    /// none on a device that reads its mail through the network's receiver,
    /// where they are kept
    var hasReports = false
    var reports = false
    /// on, and nothing goes before the person has agreed
    var isReportsWaiting = false
    var providerReports = false
    var canSetReports = false
    /// an SdkSidecarMailSpamError*, "" for none
    var errorId = ""

    var asksDisclosure: Bool { refusedId == SdkSidecarMailSpamDisclosure && !disclosureId.isEmpty }
}

final class MailSpamController: SidecarScreenController {
    private let spam: SdkSidecarMailSpamViewController

    init?(_ source: SidecarSource) {
        guard let spam = source.sidecar.openMailSpamViewController(source.api) else { return nil }
        self.spam = spam
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = spam.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { spam.start() }
    func stop() { spam.stop() }
    func close() { spam.close() }

    func read(after held: MailSpamScreen?) -> MailSpamScreen? {
        guard let snapshot = spam.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = MailSpamScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.choices = burnerValues(snapshot.choices?.len()) { index in
            snapshot.choices?.get(index).map {
                .init(
                    id: $0.key, choiceId: $0.id_, kindId: $0.kindId, modelName: $0.modelName,
                    providerName: $0.providerName, tierId: $0.tierId, isChosen: $0.selected,
                    canChoose: $0.canChoose, isWorking: $0.working, notHereId: $0.notHereId,
                    canGetModel: $0.canGetModel
                )
            }
        }
        next.chosenName = snapshot.chosenName
        next.refusedChoiceId = snapshot.refusedModelId
        next.refusedId = snapshot.refusedId
        next.disclosureId = snapshot.disclosureId
        next.hasReports = snapshot.hasReports
        next.reports = snapshot.reports
        next.isReportsWaiting = snapshot.reportsWait
        next.providerReports = snapshot.providerReports
        next.canSetReports = snapshot.canSetReports
        next.errorId = snapshot.errorId
        return next
    }

    // MARK: what the person does. Each returns at once

    func retry() { spam.refresh() }
    /// By a choice's own id. The same once more asks again whether it can be.
    func choose(_ choiceId: String) { spam.choose(choiceId) }
    /// The person has read what a report sends: it stands under the switch.
    func setReports(_ isOn: Bool) { spam.setReports(isOn) }
    func setProviderReports(_ isOn: Bool) { spam.setProviderReports(isOn) }
    func clearError() { spam.clearError() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailSpamListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailSpamChanged() { changed() }
}
