//
//  BotHarnessesController.swift
//  URnetwork
//
//  The harnesses of the person's devices and enclaves (DESIGN-UI T2) over the
//  sdk's SidecarHarnessesViewController.
//

import Foundation
import URnetworkSdk

struct BotHarnessesScreen: SidecarScreenValue {
    /// This device's own.
    struct Here {
        /// an SdkSidecarHarness*: working, ready or not open
        let statusId: String
        let sessionCount: Int

        var isOpen: Bool { statusId != SdkSidecarHarnessNotOpen }
    }

    /// One session on a harness, by the agent that leads it. Its name and its
    /// model are other people's and models' text.
    struct Agent: Identifiable {
        let id: String
        let name: String
        let model: String
        /// an SdkSidecarHarnessAgent*
        let statusId: String
        /// the session it has open, "" for none
        var runId = ""
        /// the agents that share the session, with the one that leads it
        var agentCount = 1
    }

    struct Harness: SidecarRow {
        let id: String
        let version: Int64
        let isEnclave: Bool
        /// a person's text, "" for none
        let name: String
        let statusId: String
        let sessions: [Agent]
        /// the setting of the network that denies it, an
        /// SdkSidecarHarnessDeniedBy*, "" for none
        let deniedById: String
        /// an SdkSidecarModelTier*, and whether it is off, so that the enclave
        /// gets no new work
        let tierId: String
        let isTierOff: Bool
    }

    /// This device's key for outgoing connections to other harnesses.
    struct Key {
        /// an SdkSidecarHarnessKey*
        let stateId: String
        /// the one shown, which the person's answer is about
        let review: Int64
        let networkId: String
        let deviceId: String
        let fingerprint: String

        /// what is registered stands before the person
        var isShown: Bool { stateId == SdkSidecarHarnessKeyReview || isSending }
        var isSending: Bool { stateId == SdkSidecarHarnessKeySending }
        var isBusy: Bool { stateId == SdkSidecarHarnessKeyReading || isSending }
    }

    var version: Int64 = 0
    /// nil until it is read
    var here: Here?
    var shown = KitShown.loading
    var harnesses = SidecarRows<Harness>()
    /// of all of them, whatever the rows are limited to
    var count = 0
    var workingCount = 0
    var readyCount = 0
    var awayCount = 0
    /// an SdkSidecarHarnessFilter*, "" for none
    var filterId = ""
    var isNoMatch = false
    /// the setting of the network that keeps the person's devices apart, an
    /// SdkSidecarHarnessDeniedBy*, "" for none
    var devicesDeniedById = ""
    var key: Key?
}

final class BotHarnessesController: SidecarScreenController {
    private let harnesses: SdkSidecarHarnessesViewController

    init?(_ source: SidecarSource) {
        guard let harnesses = source.sidecar.openHarnessesViewController(source.api) else { return nil }
        self.harnesses = harnesses
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = harnesses.add(BotHarnessesChanges(changed))
        return { sub?.close() }
    }

    func start() { harnesses.start() }
    func stop() { harnesses.stop() }
    func close() { harnesses.close() }

    func read(after held: BotHarnessesScreen?) -> BotHarnessesScreen? {
        sidecarRead(after: held, from: BotHarnessesScreen(), since: harnesses.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.here = snapshot.here.map { .init(statusId: $0.status, sessionCount: $0.agentCount) }
            next.shown = KitShown(snapshot.read)
            next.count = snapshot.deviceCount + snapshot.enclaveCount
            next.workingCount = snapshot.workingCount
            next.readyCount = snapshot.readyCount
            next.awayCount = snapshot.awayCount
            next.filterId = snapshot.filter
            next.isNoMatch = snapshot.noMatch
            next.devicesDeniedById = snapshot.devicesDeniedBy
            next.key = snapshot.key.map {
                .init(
                    stateId: $0.state, review: $0.review, networkId: $0.networkId, deviceId: $0.deviceId,
                    fingerprint: $0.fingerprint
                )
            }
            return next.harnesses.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotHarnessesScreen.Harness.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { harnesses.retry() }
    func loadOlder() { harnesses.loadOlder() }
    func loadNewer() { harnesses.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { harnesses.setAtNewest(isAtNewest) }
    func search(filterId: String, text: String) { harnesses.search(filterId, text: text) }
    func reviewKey() { harnesses.reviewKey() }
    /// The person's answer to exactly the key that is shown.
    func decide(_ key: BotHarnessesScreen.Key, isAgreed: Bool) { harnesses.decideKey(key.review, agreed: isAgreed) }
}

/// The controller's listener, on an sdk thread.
private final class BotHarnessesChanges: NSObject, SdkSidecarHarnessesListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func harnessesChanged() {
        changed()
    }
}

private extension BotHarnessesScreen.Harness {
    init(_ row: SdkSidecarHarnessRow) {
        id = row.key
        version = row.version
        isEnclave = row.kind == SdkSidecarHarnessEnclave
        name = row.name
        statusId = row.status
        sessions = sidecarValues(row.agents?.len(), { row.agents?.get($0) }) {
            .init(
                id: $0.agentId, name: $0.name, model: $0.modelName, statusId: $0.status, runId: $0.runId,
                agentCount: Int($0.agentCount)
            )
        }
        deniedById = row.deniedBy
        tierId = row.tierId
        isTierOff = row.tierOff
    }
}
