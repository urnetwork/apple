//
//  NamePageScreen.swift
//  URnetwork
//
//  The page Name as the sdk has it (sidecar_name_page_view_controller.go). What
//  may be claimed, by whom, what a claim would do and when a name moves is
//  decided there. Names and handles were written by people: text, and never a
//  link.
//

import Foundation
import URnetworkSdk

struct NamePageScreen: SidecarScreenValue {
    /// What a claim would do now. Nothing is claimed yet.
    struct Offer: Equatable {
        var handle = ""
        var name = ""
        /// an SdkSidecarNameOffer* and an SdkSidecarNameReason*
        var outcomeId = SdkSidecarNameOfferNo
        var reasonId = ""
        var moveAt: Date?
        var retryAt: Date?
        /// what the network gives up, "" for nothing
        var currentName = ""
        var canClaim = false
        var canClaimByRights = false
        /// what the person agrees to: another offer has another one
        var digest = ""
    }

    /// This network's last claim.
    struct Claim: Equatable {
        let id: String
        var name = ""
        /// an SdkSidecarNameClaim* and an SdkSidecarNameReason*
        var stateId = SdkSidecarNameClaimWaiting
        var reasonId = ""
        var moveAt: Date?
        /// "" for none
        var caseId = ""
        var canCancel = false
    }

    /// Somebody's claim on this network's name.
    struct Notice: Equatable {
        let id: String
        var name = ""
        /// SdkSidecarNameClaimWaiting or Person
        var stateId = SdkSidecarNameClaimWaiting
        var moveAt: Date?
        var daysLeft: Int64 = 0
        var nextName = ""
        /// the address that stays, and the one that ends; "" for none
        var labelHost = ""
        var addressHost = ""
        var isObjected = false
        var caseId = ""
        var canHandOver = false
        var canObject = false
    }

    /// The sheet that picks a new name and lets the claimed one go.
    struct HandOver: Equatable {
        var name = ""
        /// what stands in the field at first
        var newName = ""
        /// an SdkSidecarNameError*, "" for none
        var nameErrorId = ""
        var mailUntil: Date?
        var canSend = false
        var digest = ""
    }

    /// The sheet that objects.
    struct Objection: Equatable {
        var name = ""
        var canSend = false
        var leftOver: Int64 = 0
        var errorId = ""
        var isAccepted = false
    }

    /// A name that went to another network.
    struct Moved: Equatable {
        var name = ""
        var at: Date?
        /// the next change counts toward no limit
        var isRenameFree = false
    }

    struct Address: Identifiable, Equatable {
        let host: String
        /// an SdkSidecarNameAddress*
        var stateId = SdkSidecarNameAddressOff
        var until: Date?
        var hasNoMail = false
        var canPublish = false
        var canEnd = false

        var id: String { host }
    }

    struct CaseRow: Identifiable, Equatable {
        let id: String
        /// SdkSidecarNameCase* values
        var kindId = ""
        var name = ""
        var stateId = ""
        var roleId = ""
        var answerBy: Date?
        var isWaiting = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var name = ""
    /// the address that never changes, "" for none
    var labelHost = ""
    /// an SdkSidecarNameBinding*
    var bindingId = SdkSidecarNameBindingNone
    var handle = ""
    var showsHandle = false
    var canAct = false
    var canClaim = false
    var canShowHandle = false
    /// the claim's sheet: an SdkSidecarNameStep*
    var stepId = SdkSidecarNameStepNone
    var errorId = ""
    var retryAt: Date?
    /// a new one is opened in the browser each time the version rises
    var browserPage: TeamSecret?
    var browserVersion: Int64 = 0
    var offer: Offer?
    var claim: Claim?
    var notice: Notice?
    var handOver: HandOver?
    var objection: Objection?
    var moved: Moved?
    var address: Address?
    var retiring: [Address] = []
    var cases: [CaseRow] = []
    /// something is sent: every button but Cancel waits
    var isWorking = false

    var isClaiming: Bool { stepId != SdkSidecarNameStepNone }
    /// a sheet is over the page, and says what went wrong itself
    var hasSheet: Bool { isClaiming || handOver != nil || objection != nil }

    /// The case about the name that moved, "" for none.
    var movedCaseId: String {
        moved.flatMap { moved in cases.first { $0.name == moved.name }?.id } ?? ""
    }
}

extension NamePageScreen {
    init(_ snapshot: SdkSidecarNamePageSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        name = snapshot.name
        labelHost = snapshot.labelHost
        bindingId = snapshot.bindingId
        handle = snapshot.handle
        showsHandle = snapshot.showsHandle
        canAct = snapshot.canAct
        canClaim = snapshot.canClaim
        canShowHandle = snapshot.canShowHandle
        stepId = snapshot.stepId
        errorId = snapshot.errorId
        retryAt = sidecarDate(millis: snapshot.retryAtMillis)
        browserPage = TeamSecret(snapshot.browserUrl)
        browserVersion = snapshot.browserUrlVersion
        offer = snapshot.offer.map {
            Offer(
                handle: $0.handle, name: $0.name, outcomeId: $0.outcomeId, reasonId: $0.reasonId,
                moveAt: sidecarDate(millis: $0.moveAtMillis), retryAt: sidecarDate(millis: $0.retryAtMillis),
                currentName: $0.currentName, canClaim: $0.canClaim, canClaimByRights: $0.canClaimByRights,
                digest: $0.digest
            )
        }
        claim = snapshot.claim.map {
            Claim(
                id: $0.id_, name: $0.name, stateId: $0.stateId, reasonId: $0.reasonId,
                moveAt: sidecarDate(millis: $0.moveAtMillis), caseId: $0.caseId, canCancel: $0.canCancel
            )
        }
        notice = snapshot.notice.map {
            Notice(
                id: $0.id_, name: $0.name, stateId: $0.stateId, moveAt: sidecarDate(millis: $0.moveAtMillis),
                daysLeft: $0.daysLeft, nextName: $0.nextName, labelHost: $0.labelHost, addressHost: $0.addressHost,
                isObjected: $0.objected, caseId: $0.caseId, canHandOver: $0.canHandOver, canObject: $0.canObject
            )
        }
        handOver = snapshot.handOver.map {
            HandOver(
                name: $0.name, newName: $0.newName, nameErrorId: $0.nameErrorId,
                mailUntil: sidecarDate(millis: $0.mailUntilMillis), canSend: $0.canSend, digest: $0.digest
            )
        }
        objection = snapshot.objection.map {
            Objection(
                name: $0.name, canSend: $0.canSend, leftOver: $0.leftOver, errorId: $0.errorId, isAccepted: $0.accepted
            )
        }
        moved = snapshot.moved.map {
            Moved(name: $0.name, at: sidecarDate(millis: $0.movedAtMillis), isRenameFree: $0.freeRename)
        }
        address = snapshot.address.map(Address.init)
        retiring = sidecarValues(snapshot.retiring?.len(), { snapshot.retiring?.get($0) }, Address.init)
        cases = sidecarValues(snapshot.cases?.len(), { snapshot.cases?.get($0) }) {
            CaseRow(
                id: $0.id_, kindId: $0.kindId, name: $0.name, stateId: $0.stateId, roleId: $0.roleId,
                answerBy: sidecarDate(millis: $0.answerByMillis), isWaiting: $0.waitsForAnswer
            )
        }
        isWorking = snapshot.working
    }
}

private extension NamePageScreen.Address {
    init(_ address: SdkSidecarNameAddress) {
        self.init(
            host: address.host, stateId: address.stateId, until: sidecarDate(millis: address.untilMillis),
            hasNoMail: address.noMail, canPublish: address.canPublish, canEnd: address.canEnd
        )
    }
}
