//
//  CloudValues.swift
//  URnetwork
//
//  A machine in the person's own cloud, as both of its pages show it (sdk,
//  sidecar_cloud_view_rules.go).
//

import Foundation
import URnetworkSdk

struct CloudMachine: Identifiable {
    /// what its acts and its page name
    let id: String
    let cloudId: String
    /// the project or the account it is billed to
    let accountName: String
    let regionId: String
    let kindId: String
    let sizeId: String
    let diskGib: Int64
    /// who vouches for an enclave, "" for another machine
    let confidentialId: String
    /// an SdkSidecarCloudMachine* state
    let stateId: String
    /// why the cloud stopped it, in its own words
    let reasonText: String
    /// the network's store is on its disk
    let holdsStore: Bool
    /// millionths of a dollar a month, 0 for no price
    let monthlyMicros: Int64
    let errorId: String
    let errorText: String
    /// an enclave whose making was cut off where it can't go on: it stays in
    /// the person's cloud, and may cost money there, until they delete it
    let isUnfinished: Bool
    /// an SdkSidecarModelTier*, and whether it is off, so that the enclave
    /// gets no new work
    let tierId: String
    let isTierOff: Bool
}

/// What the choices cost a month. A yes names the version it was shown with.
struct CloudPrice {
    let version: Int64
    let monthlyMicros: Int64
    let confidentialId: String
}

/// How the last act went.
struct CloudNotice {
    let id: String
    /// an SdkSidecarCloudError*, or the cloud's own
    let errorId: String
    let text: String

    /// Nil where there is none.
    init?(id: String, errorId: String, text: String) {
        guard !id.isEmpty else { return nil }
        self.id = id
        self.errorId = errorId
        self.text = text
    }
}

extension CloudMachine {
    init(_ machine: SdkSidecarCloudMachine) {
        self.init(
            id: machine.key, cloudId: machine.cloudId, accountName: machine.accountName, regionId: machine.regionId,
            kindId: machine.kindId, sizeId: machine.sizeId, diskGib: machine.diskByteCount >> 30,
            confidentialId: machine.confidentialId, stateId: machine.stateId, reasonText: machine.reasonText,
            holdsStore: machine.holdsStore, monthlyMicros: machine.monthlyMicros, errorId: machine.errorId,
            errorText: machine.errorText, isUnfinished: machine.isUnfinished,
            tierId: machine.tierId, isTierOff: machine.tierOff
        )
    }
}

extension CloudPrice {
    init(_ price: SdkSidecarCloudPrice) {
        self.init(
            version: price.version, monthlyMicros: price.monthlyMicros, confidentialId: price.confidentialId
        )
    }
}
