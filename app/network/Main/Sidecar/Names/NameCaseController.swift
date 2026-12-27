//
//  NameCaseController.swift
//  URnetwork
//
//  A case about a name as the sdk has it (sidecar_name_case_view_controller.go):
//  who may write, until when, and what became of it is decided there. Texts and
//  links are other people's.
//

import Foundation
import URnetworkSdk

struct NameCaseScreen: SidecarScreenValue {
    struct Entry: Identifiable, Equatable {
        let id: String
        var at: Date?
        /// SdkSidecarNameCaseBy* and SdkSidecarNameCaseEntry*
        var byId = ""
        var kindId = ""
        var text = ""
        var links: [String] = []
        /// an SdkSidecarNameStage*, and whether it is the first shown of its
        /// stage, which has the heading over it
        var stageId = ""
        var startsStage = false
    }

    struct Decision: Equatable {
        /// an SdkSidecarNameDecision*
        var outcomeId = ""
        var reason = ""
        var at: Date?
        /// when the name moves, nil where it stays or moved already
        var moveAt: Date?
    }

    struct Appeal: Equatable {
        var byId = ""
        var text = ""
        var at: Date?
        /// nil while another person reads it
        var decision: Decision?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var name = ""
    /// SdkSidecarNameCase* values
    var kindId = ""
    var roleId = ""
    var stateId = ""
    /// an SdkSidecarNameGround*, "" for none
    var groundId = ""
    var mark = ""
    var office = ""
    var number = ""
    var links: [String] = []
    /// what the claimant puts on their official page, "" for none
    var profileToken = ""
    var answerBy: Date?
    var decideBy: Date?
    var appealBy: Date?
    /// oldest first, those that the search leaves
    var entries: [Entry] = []
    /// an SdkSidecarNameSize*, by the number of all
    var sizeId = SdkSidecarNameSizeSmall
    var decision: Decision?
    var appeal: Appeal?
    /// what the text field is for: an SdkSidecarNameWrites*
    var writesId = SdkSidecarNameWritesNone
    var leftOver: Int64 = 0
    var textErrorId = ""
    var canSend = false
    /// the fields are emptied each time it rises
    var sentVersion: Int64 = 0
    var canExtend = false
    var canWithdraw = false
    /// a name that was given to somebody without a network waits until then,
    /// nil for none, and whoever is signed in can have it for this network now
    var takeBy: Date?
    var canTake = false
    var isWorking = false
    var errorId = ""
}

final class NameCaseController: SidecarScreenController {
    private let nameCase: SdkSidecarNameCaseViewController

    init?(_ api: SdkApi, caseId: String) {
        // somebody who is signed in has no key of a case
        guard let nameCase = api.openSidecarNameCaseViewController(caseId, caseKey: "") else { return nil }
        self.nameCase = nameCase
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = nameCase.add(NameCaseChanges(changed))
        return { sub?.close() }
    }

    func start() { nameCase.start() }
    func stop() { nameCase.stop() }
    func close() { nameCase.close() }

    func read(after held: NameCaseScreen?) -> NameCaseScreen? {
        sidecarRead(after: held, from: NameCaseScreen(), since: nameCase.getSnapshotSince) { next, snapshot in
            next = NameCaseScreen(snapshot)
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { nameCase.refresh() }
    func set(text: String, links: String, isAccepted: Bool) {
        nameCase.setText(text, links: links, accepted: isAccepted)
    }
    func send(_ writesId: String) { nameCase.send(writesId) }
    func extend() { nameCase.extend() }
    func withdraw() { nameCase.withdraw() }
    func search(_ text: String) { nameCase.setQuery(text) }
    /// The network's present name goes for it.
    func take() { nameCase.take() }
}

/// The controller's listener, on an sdk thread.
private final class NameCaseChanges: NSObject, SdkSidecarNameCaseViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func nameCaseChanged() {
        changed()
    }
}

private extension NameCaseScreen {
    init(_ snapshot: SdkSidecarNameCaseSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        name = snapshot.name
        kindId = snapshot.kindId
        roleId = snapshot.roleId
        stateId = snapshot.stateId
        groundId = snapshot.groundId
        mark = snapshot.mark
        office = snapshot.markOffice
        number = snapshot.markNumber
        links = snapshot.links.map(sidecarStrings) ?? []
        profileToken = snapshot.profileToken
        answerBy = sidecarDate(millis: snapshot.answerByMillis)
        decideBy = sidecarDate(millis: snapshot.decideByMillis)
        appealBy = sidecarDate(millis: snapshot.appealByMillis)
        entries = sidecarValues(snapshot.entries?.len(), { snapshot.entries?.get($0) }) {
            Entry(
                id: $0.id_, at: sidecarDate(millis: $0.timeMillis), byId: $0.byId, kindId: $0.kindId, text: $0.text,
                links: $0.links.map(sidecarStrings) ?? [], stageId: $0.stageId, startsStage: $0.startsStage
            )
        }
        sizeId = snapshot.sizeId
        decision = snapshot.decision.map(Decision.init)
        appeal = snapshot.appeal.map {
            Appeal(
                byId: $0.byId, text: $0.text, at: sidecarDate(millis: $0.timeMillis),
                decision: $0.decision.map(Decision.init)
            )
        }
        writesId = snapshot.writesId
        leftOver = snapshot.leftOver
        textErrorId = snapshot.textErrorId
        canSend = snapshot.canSend
        sentVersion = snapshot.sentVersion
        canExtend = snapshot.canExtend
        canWithdraw = snapshot.canWithdraw
        takeBy = sidecarDate(millis: snapshot.takeByMillis)
        canTake = snapshot.canTake
        isWorking = snapshot.working
        errorId = snapshot.errorId
    }
}

private extension NameCaseScreen.Decision {
    init(_ decision: SdkSidecarNameDecision) {
        self.init(
            outcomeId: decision.outcomeId, reason: decision.reason, at: sidecarDate(millis: decision.timeMillis),
            moveAt: sidecarDate(millis: decision.moveAtMillis)
        )
    }
}
