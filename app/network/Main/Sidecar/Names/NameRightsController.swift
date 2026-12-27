//
//  NameRightsController.swift
//  URnetwork
//
//  A name claimed by a mark, or as one's own, as the sdk has it
//  (sidecar_name_forms_view_controller.go). What is missing or wrong is decided
//  there.
//

import Foundation
import URnetworkSdk

struct NameRightsScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// an SdkSidecarNameForm*
    var stateId = SdkSidecarNameFormWriting
    /// the first field that is missing or wrong, and an SdkSidecarNameError*
    var fieldId = ""
    var fieldErrorId = ""
    var canSend = false
    var showsMark = false
    var showsNumber = false
    var errorId = ""
    var retryAt: Date?
    /// once it was sent
    var caseId = ""

    var isSending: Bool { stateId == SdkSidecarNameFormSending }
    var isSent: Bool { stateId == SdkSidecarNameFormSent }

    /// What is wrong with a field, nil for nothing.
    func error(of fieldId: String) -> String? {
        self.fieldId == fieldId ? NameWords.error(fieldErrorId) : nil
    }
}

/// What the person typed, as it goes to the controller at each change.
struct NameRightsFields: Equatable {
    var name = ""
    /// an SdkSidecarNameGround*, "" until the person picks one
    var groundId = ""
    var mark = ""
    var office = ""
    var number = ""
    var text = ""
    var links = ""
    var claimantName = ""
    var represents = ""
    var email = ""
    var isAccepted = false
}

final class NameRightsController: SidecarScreenController {
    private let rights: SdkSidecarNameRightsViewController

    init?(_ api: SdkApi) {
        guard let rights = api.openSidecarNameRightsViewController(NameLocale.now) else { return nil }
        self.rights = rights
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = rights.add(NameRightsChanges(changed))
        return { sub?.close() }
    }

    func start() { rights.start() }
    func stop() { rights.stop() }
    func close() { rights.close() }

    func read(after held: NameRightsScreen?) -> NameRightsScreen? {
        sidecarRead(after: held, from: NameRightsScreen(), since: rights.getSnapshotSince) { next, snapshot in
            next = NameRightsScreen(
                version: snapshot.version, stateId: snapshot.stateId, fieldId: snapshot.fieldId,
                fieldErrorId: snapshot.fieldErrorId, canSend: snapshot.canSend, showsMark: snapshot.showsMark,
                showsNumber: snapshot.showsNumber, errorId: snapshot.errorId,
                retryAt: sidecarDate(millis: snapshot.retryAtMillis), caseId: snapshot.caseId
            )
            return true
        }
    }

    func set(_ typed: NameRightsFields) {
        let fields = SdkSidecarNameRightsFields()
        fields.name = typed.name
        fields.groundId = typed.groundId
        fields.mark = typed.mark
        fields.markOffice = typed.office
        fields.markNumber = typed.number
        fields.text = typed.text
        fields.links = typed.links
        fields.claimantName = typed.claimantName
        fields.represents = typed.represents
        fields.contactEmail = typed.email
        fields.accepted = typed.isAccepted
        rights.setFields(fields)
    }

    func sendClaim() { rights.send() }
}

/// The language of the app, for the mails about a claim or a report.
enum NameLocale {
    static var now: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

/// The controller's listener, on an sdk thread.
private final class NameRightsChanges: NSObject, SdkSidecarNameRightsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func nameRightsChanged() {
        changed()
    }
}
