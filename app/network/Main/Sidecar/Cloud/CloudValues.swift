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
    /// set where only a removed device wrote it down and nobody has checked it
    /// since: its cloud, place and kind are that device's words, and nothing
    /// here can act on it
    var unchecked: Unchecked?
    /// what it consists of in the cloud, empty where that isn't known
    var parts: [CloudPart] = []
    /// the network is without an indexer once it is deleted
    var endsIndexer = false

    /// Nothing of it costs money or holds data any more, and its delete waits
    /// for the rest.
    var isEmptied: Bool { stateId == SdkSidecarCloudMachineEmptied }

    struct Unchecked: Equatable {
        /// "" where none is known
        var deviceName = ""
        /// that device had taken it off its list, as after a delete
        var isOffItsList = false
        /// the cloud's own page of it, nil for none
        var console: URL?
    }

    /// One that isn't made goes on in its setup. An unchecked one reads as
    /// failed too, and has nothing to go on with.
    var isInSetup: Bool {
        unchecked == nil && [SdkSidecarCloudMachineCreating, SdkSidecarCloudMachineFailed].contains(stateId)
    }
}

/// What the choices cost a month. A yes names the version it was shown with.
struct CloudPrice {
    let version: Int64
    let monthlyMicros: Int64
    let confidentialId: String
    /// what `monthlyMicros` is the sum of, 0 for no price
    var machineMicros: Int64 = 0
    var diskMicros: Int64 = 0
    var bootDiskMicros: Int64 = 0
    var addressMicros: Int64 = 0
    /// the day of the cloud's prices, nil where the cloud was asked now
    var pricesDay: Date?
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
            tierId: machine.tierId, isTierOff: machine.tierOff,
            unchecked: machine.isUnchecked ? Unchecked(
                deviceName: machine.byDeviceName, isOffItsList: machine.byDeviceRemoved,
                console: Unchecked.page(machine.consoleUrl)
            ) : nil,
            parts: CloudPart.all(machine.parts), endsIndexer: machine.endsIndexer
        )
    }
}

extension CloudMachine.Unchecked {
    /// Only a page of the web is opened.
    static func page(_ address: String) -> URL? {
        guard let url = URL(string: address), url.scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }
}

extension CloudPrice {
    init(_ price: SdkSidecarCloudPrice) {
        self.init(
            version: price.version, monthlyMicros: price.monthlyMicros, confidentialId: price.confidentialId,
            machineMicros: price.machineMicros, diskMicros: price.diskMicros, bootDiskMicros: price.bootDiskMicros,
            addressMicros: price.addressMicros, pricesDay: Self.day(price.pricesDate)
        )
    }

    /// A day of the calendar, written as 2026-12-24.
    static func day(_ text: String) -> Date? {
        try? Date(text, strategy: .iso8601.year().month().day())
    }
}
