//
//  BotEnclaveController.swift
//  URnetwork
//
//  An enclave for the person's agents (DESIGN-UI T3, T67) over the sdk's
//  SidecarComputePlansViewController, which has the sellers, their prices and
//  the start of one.
//

import Foundation
import URnetworkSdk

struct BotEnclaveScreen: SidecarScreenValue {
    /// A saved enclave of the person's, which can be started again.
    struct Enclave: Identifiable {
        let id: String
        let name: String
        let isRunning: Bool
        /// its month is set aside until then, with what is left of it
        let reservedUntil: Date?
        let reserveLeftNanoUsd: Int64
        let isChosen: Bool
    }

    /// Someone who sells the machine by the hour, or a cloud the person
    /// connected.
    struct Seller: Identifiable {
        let id: String
        /// "" for a cloud of the person's own
        let provider: String
        /// what the screens call it
        let providerName: String
        let label: String
        /// where the seller says it is, which proves nothing
        let regionClaim: String
        let hourNanoUsd: Int64
        /// how much a month is above the cheapest
        let moreNanoUsd: Int64
        let isChosen: Bool
        /// aws or gcp, "" for a seller; whose it is, and what its holder could
        /// do, an SdkSidecarComputeCloud*
        let cloud: String
        let cloudHolder: String
        let cloudLineId: String
    }

    /// What the device would start.
    struct Terms {
        let name: String
        let shape: String
        let provider: String
        let providerName: String
        let label: String
        let regionClaim: String
        let hourNanoUsd: Int64
        let isReserved: Bool
        let reserveNanoUsd: Int64
    }

    /// The text to read and accept first.
    struct Disclosure {
        let id: String
        let version: Int64
        let label: String
        let asks: String
        let summary: String
        let exposed: [String]
        let privateLines: [String]
    }

    struct Launch {
        var shown = KitShown.loading
        /// an SdkSidecarComputeLaunch*
        var stateId = ""
        /// an SdkSidecarComputeError*
        var errorId = ""
        var name = ""
        var shape = ""
        /// the saved enclave that is started again, "" for a new one
        var restartId = ""
        /// "" until the person chose one
        var provider = ""
        var isReserved = false
        var reserveNanoUsd: Int64 = 0
        /// what the shape costs a month above the smallest one
        var shapeMoreNanoUsd: Int64 = 0
        var isLarge = false
        var search = ""
        var sellerCount = 0
        var terms: Terms?
        var disclosure: Disclosure?
    }

    struct Button {
        /// an SdkSidecarComputeAct*, "" for no button
        var actId = ""
        var isReady = false
        var isBusy = false
        /// why it is off, an SdkSidecarComputeReason*
        var reasonId = ""
        /// what pressing it agrees to
        var offerId = ""
    }

    var version: Int64 = 0
    /// an SdkSidecarComputeSheet*: another than the enclave's where the month
    /// doesn't fit in the balance
    var sheetId = ""
    var canDismiss = true
    var launch: Launch?
    var enclaves: [Enclave] = []
    var shapes: [String] = []
    /// the cheapest first
    var sellers: [Seller] = []
    var button = Button()
}

final class BotEnclaveController: SidecarScreenController {
    private let plans: SdkSidecarComputePlansViewController
    /// on the holder's queue
    private var isOpened = false

    init?(_ source: SidecarSource, networkId: String, memberId: String) {
        guard let plans = source.sidecar.openComputePlansViewController(source.api) else { return nil }
        self.plans = plans
        // a disclosure is accepted by the person signed in, in the enrollment
        // they have now: the core refuses any other
        plans.setMember(
            source.api, networkId: networkId, memberId: memberId, generation: Self.generation(of: source.sidecar),
            locale: SidecarHost.languageTag
        )
    }

    private static func generation(of sidecar: SdkSidecar) -> Int64 {
        struct Enrollment: Decodable {
            let generation: Int64
        }
        let text = sidecar.getEnrollment()
        return (try? JSONDecoder().decode(Enrollment.self, from: Data(text.utf8)))?.generation ?? 0
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plans.add(BotEnclaveChanges(changed))
        return { sub?.close() }
    }

    func start() {
        plans.start()
        if !isOpened {
            isOpened = true
            plans.openEnclave(SdkSidecarComputeSheetTask)
        }
    }

    func stop() { plans.stop() }
    func close() { plans.close() }

    func read(after held: BotEnclaveScreen?) -> BotEnclaveScreen? {
        plans.getSnapshotSince(held?.version ?? 0).map(BotEnclaveScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { plans.refresh() }
    func setName(_ name: String) { plans.setEnclaveName(name) }
    func setShape(_ shape: String) { plans.setEnclaveShape(shape) }
    func choose(_ seller: BotEnclaveScreen.Seller) { plans.chooseSeller(seller.provider) }
    func setReserved(_ isReserved: Bool) { plans.setReserve(isReserved) }
    /// "" for a new one.
    func choose(enclaveId: String) { plans.chooseEnclave(enclaveId) }
    func search(_ text: String) { plans.searchSellers(text) }
    func showMoreSellers() { plans.moreSellers() }
    /// Its text stands before the person: only then can it be accepted.
    func shown(_ disclosure: BotEnclaveScreen.Disclosure) {
        plans.disclosureShown(disclosure.id, version: disclosure.version)
    }
    /// Does what the button said as it was shown.
    func proceed(_ button: BotEnclaveScreen.Button) { plans.proceed(button.offerId) }
    func dismiss() { plans.dismiss() }
}

/// The controller's listener, on an sdk thread.
private final class BotEnclaveChanges: NSObject, SdkSidecarComputePlansListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func computePlansChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension BotEnclaveScreen {
    init(_ snapshot: SdkSidecarComputePlansSnapshot) {
        version = snapshot.version
        sheetId = snapshot.sheet
        canDismiss = snapshot.canDismiss
        launch = snapshot.launch.map(Launch.init)
        enclaves = sidecarValues(snapshot.enclaves?.len(), { snapshot.enclaves?.get($0) }) {
            Enclave(
                id: $0.enclaveId, name: $0.name, isRunning: $0.running,
                reservedUntil: sidecarDate(millis: $0.reservedUntilMillis), reserveLeftNanoUsd: $0.reserveLeftNanoUsd,
                isChosen: $0.chosen
            )
        }
        shapes = snapshot.shapes.map(sidecarStrings) ?? []
        sellers = sidecarValues(snapshot.sellers?.len(), { snapshot.sellers?.get($0) }) {
            Seller(
                id: $0.key, provider: $0.provider, providerName: $0.providerName, label: $0.label,
                regionClaim: $0.regionClaim,
                hourNanoUsd: $0.hourNanoUsd, moreNanoUsd: $0.moreNanoUsd, isChosen: $0.chosen, cloud: $0.cloud,
                cloudHolder: $0.cloudHolder, cloudLineId: $0.cloudLine
            )
        }
        if let button = snapshot.button {
            self.button = Button(
                actId: button.act,
                isReady: button.state == SdkSidecarComputeButtonReady,
                isBusy: button.state == SdkSidecarComputeButtonBusy || button.reason == SdkSidecarComputeReasonLoading,
                reasonId: button.reason,
                offerId: button.offerId
            )
        }
    }
}

private extension BotEnclaveScreen.Launch {
    init(_ launch: SdkSidecarComputeLaunch) {
        shown = KitShown(launch.read)
        stateId = launch.state
        errorId = launch.errorId
        name = launch.name
        shape = launch.shape
        restartId = launch.restartId
        provider = launch.provider
        isReserved = launch.reserve
        reserveNanoUsd = launch.reserveNanoUsd
        shapeMoreNanoUsd = launch.shapeMoreNanoUsd
        isLarge = launch.layout == SdkSidecarComputeLayoutLarge
        search = launch.search
        sellerCount = Int(launch.sellerCount)
        terms = launch.terms.map {
            BotEnclaveScreen.Terms(
                name: $0.name, shape: $0.shape, provider: $0.provider, providerName: $0.providerName,
                label: $0.label, regionClaim: $0.regionClaim, hourNanoUsd: $0.hourNanoUsd,
                isReserved: $0.reserve, reserveNanoUsd: $0.reserveNanoUsd
            )
        }
        disclosure = launch.disclosure.map {
            BotEnclaveScreen.Disclosure(
                id: $0.id_, version: $0.version, label: $0.label, asks: $0.asks, summary: $0.summary,
                exposed: $0.exposedLines.map(sidecarStrings) ?? [], privateLines: $0.privateLines.map(sidecarStrings) ?? []
            )
        }
    }
}
