//
//  ProviderStatusStore.swift
//  URnetwork
//
//  This device's provider status from the server (P008): the sdk
//  ProviderStatusViewController polls GET /network/provider-status about once
//  a minute while started. The controller runs in the app process (it reads
//  the server through the app's api), so its getters are local reads.
//

import Foundation
import SwiftUI
import URnetworkSdk

/// One read of the controller, taken on the main queue after it reports a
/// change. Everything about this device comes from one status object, so a
/// poll that lands between two getters cannot mix two answers.
struct ProviderStatusSnapshot: Equatable {
    /// what the demand area shows (an SdkProviderDemandArea value) and
    /// whether "Why?" follows it: the sdk controller's one rule (its
    /// GetDemandView), loading until a poll answers
    var demandArea: String = SdkProviderDemandAreaLoading
    var showsWhy: Bool = false
    /// the reason code (ProviderStatusReason*) and its English text, "" without
    /// a status
    var reason: String = ""
    var reasonText: String = ""
    /// the appearances per minute, oldest first; nil without a histogram
    var appearancesPerMinute: [Int64]? = nil
    var numbers: [ProviderStatusNumber] = []
    var country: ProviderStatusCountry? = nil
    /// this device's data in the newest settled SN25 epoch (its status's
    /// Provided): the epoch, 0 without one, the usage bytes SN25 counted, and
    /// whether SN25 paid nothing for them because no payout wallet was
    /// connected
    var providedEpoch: Int64 = 0
    var providedByteCount: Int64 = 0
    var providedUnpaid: Bool = false
    /// the network's data in the newest settled epoch, over all its devices,
    /// that SN25 did not pay for want of a payout wallet: the epoch, 0
    /// without one, and the bytes
    var networkProvidedEpoch: Int64 = 0
    var unpaidByteCount: Int64 = 0

    var presentation: ProviderStatusPresentation {
        providerStatusPresentation(
            demandArea: demandArea,
            showsWhy: showsWhy,
            appearancesPerMinute: appearancesPerMinute
        )
    }
}

/// The sdk controller as the store drives it. A protocol so the owner test can
/// stand in for the sdk.
protocol ProviderStatusControlling: AnyObject {
    /// Polls the server about once a minute until stopped.
    func start()
    /// Stops polling; the last snapshot stays readable.
    func stop()
    /// Polls now, if started.
    func refresh()
    /// Calls `changed` after every poll, until the subscription is closed.
    func addStatusListener(_ changed: @escaping () -> Void) -> SdkSubProtocol?
    /// The controller's current state, from one status object.
    func readSnapshot() -> ProviderStatusSnapshot
}

/// What opens and closes the controller: the device in the app.
protocol ProviderStatusControllerOwner: AnyObject {
    /// A new controller for this device, nil when there is none.
    func openProviderStatusController() -> ProviderStatusControlling?
    /// Closes a controller this owner opened.
    func closeProviderStatusController(_ controller: ProviderStatusControlling)
}

/**
 * Publishes this device's provider status for the provider statistics.
 *
 * The controller opens the first time the demand chart shows (never while
 * providing is disabled, when the chart does not show), polls only while it
 * shows (`setVisible`), and closes with the typed close when the device goes
 * or the presentation suspends (`reset`). A stopped controller keeps its last
 * snapshot, so a chart that shows again has it at once while the next poll
 * runs.
 */
@MainActor
class ProviderStatusStore: ObservableObject {

    @Published private(set) var snapshot = ProviderStatusSnapshot()

    private var owner: ProviderStatusControllerOwner?
    private var controller: ProviderStatusControlling?
    private var statusSub: SdkSubProtocol?
    // the typed close goes through the device and runs here, off the main
    // actor (DeviceStores)
    private let deviceWorkQueue: DispatchQueue
    // advanced by every reset: a report from a retired controller changes
    // nothing, after the next setup too
    private var generation = 0

    // true while the provider statistics show the demand chart
    private var visible = false

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    /// Reads the status through `device`.
    func setup(_ device: SdkDeviceRemote) {
        setup(owner: device)
    }

    /// Reads the status through `owner`, opening its controller at once when
    /// the chart already shows.
    func setup(owner: ProviderStatusControllerOwner) {
        reset()

        self.owner = owner
        if visible {
            startController()
        }
    }

    /// Closes the controller and drops the device and its snapshot.
    func reset() {
        generation += 1
        closeController()
        owner = nil
        snapshot = ProviderStatusSnapshot()
    }

    /**
     * The provider statistics report whether the demand chart shows: on
     * screen with providing enabled. The controller polls only while it does.
     */
    func setVisible(_ nextVisible: Bool) {
        guard visible != nextVisible else {
            return
        }
        visible = nextVisible
        if visible {
            startController()
        } else {
            controller?.stop()
        }
    }

    /// Asks for the status now, as the pull to refresh does: the controller
    /// otherwise waits for its next poll, up to a minute after a failed one. Off
    /// screen the controller is stopped, and the next showing polls at once.
    func refresh() {
        guard visible else {
            return
        }
        controller?.refresh()
    }

    /// Opens the controller the first time, then starts it polling.
    private func startController() {
        if controller == nil, let owner, let controller = owner.openProviderStatusController() {
            self.controller = controller
            let generation = self.generation
            statusSub = controller.addStatusListener { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.generation == generation else {
                        return
                    }
                    self.update()
                }
            }
        }
        controller?.start()
        update()
    }

    /// Stops following the controller, then stops and closes it. The typed
    /// close goes through the device and runs on the device work queue
    /// (DeviceStores); the listener and the stop are the controller's own.
    private func closeController() {
        // the listener goes first, so nothing reads a closed controller
        statusSub?.close()
        statusSub = nil
        if let controller {
            controller.stop()
            let owner = self.owner
            closeOnDeviceWorkQueue(deviceWorkQueue, []) {
                owner?.closeProviderStatusController(controller)
            }
        }
        controller = nil
    }

    /// Reads the controller's snapshot.
    private func update() {
        guard let controller else {
            return
        }
        let snapshot = controller.readSnapshot()
        // the listener fires after every poll; publish only real changes
        if snapshot != self.snapshot {
            self.snapshot = snapshot
        }
    }
}

/// The sdk's provider status listener, calling a closure.
private class ProviderStatusListener: NSObject, SdkProviderStatusListenerProtocol {
    private let callback: () -> Void

    init(_ callback: @escaping () -> Void) {
        self.callback = callback
    }

    func providerStatusChanged() {
        callback()
    }
}

extension SdkProviderStatusViewController: ProviderStatusControlling {

    func addStatusListener(_ changed: @escaping () -> Void) -> SdkSubProtocol? {
        add(ProviderStatusListener(changed))
    }

    func readSnapshot() -> ProviderStatusSnapshot {
        let status = getProviderStatus()
        let demandView = getDemandView()
        var snapshot = ProviderStatusSnapshot(
            demandArea: demandView?.area ?? SdkProviderDemandAreaLoading,
            showsWhy: demandView?.showsWhy ?? false,
            reason: status?.reason ?? "",
            reasonText: status?.reasonText ?? ""
        )
        if let appearances = status?.appearances {
            var counts: [Int64] = []
            if let list = appearances.appearancesPerMinute {
                counts.reserveCapacity(list.len())
                for i in 0..<list.len() {
                    counts.append(list.get(i))
                }
            }
            snapshot.appearancesPerMinute = counts
        }
        if let ranking = status?.ranking {
            for i in 0..<ranking.len() {
                if let number = ranking.get(i) {
                    snapshot.numbers.append(ProviderStatusNumber(number))
                }
            }
        }
        if let country = status?.country {
            snapshot.country = ProviderStatusCountry(
                country: country.country,
                countryCode: country.countryCode
            )
        }
        // nil while the server has read no settled epoch
        if let provided = status?.provided {
            snapshot.providedEpoch = provided.epoch
            snapshot.providedByteCount = provided.usageByteCount
            snapshot.providedUnpaid = provided.payout == SdkProviderStatusProvidedUnpaid
        }
        snapshot.networkProvidedEpoch = getProvidedEpoch()
        snapshot.unpaidByteCount = getUnpaidByteCount()
        return snapshot
    }
}

extension SdkDeviceRemote: ProviderStatusControllerOwner {

    func openProviderStatusController() -> ProviderStatusControlling? {
        openProviderStatusViewController()
    }

    func closeProviderStatusController(_ controller: ProviderStatusControlling) {
        // the typed close (closeProviderStatusViewController), which also ends
        // the manager's ownership of the controller
        if let viewController = controller as? SdkProviderStatusViewController {
            close(viewController)
        }
    }
}

extension ProviderStatusNumber {

    /// A copy of the sdk's number.
    init(_ number: SdkProviderRankingNumber) {
        var reasonLines: [ProviderStatusReasonLine] = []
        if let lines = number.reasonLines {
            for i in 0..<lines.len() {
                if let line = lines.get(i) {
                    reasonLines.append(ProviderStatusReasonLine(
                        label: line.label,
                        count: line.count,
                        text: line.text
                    ))
                }
            }
        }
        self.init(
            name: number.name,
            hasValue: number.hasValue,
            value: number.value,
            hasMinimum: number.hasMinimum,
            minimum: number.minimum,
            hasMaximum: number.hasMaximum,
            maximum: number.maximum,
            passes: number.passes,
            count: number.count,
            total: number.total,
            reasonLines: reasonLines
        )
    }
}
