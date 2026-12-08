//
//  AccountPointsViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/05/29.
//

import Foundation
import URnetworkSdk

/// The account points the Account, Earnings and Refer screens show, the sdk's
/// AccountPointsViewController's (owner, 2026-12-08, through the coordinator:
/// Apple moves onto the controller and makes no points request of its own).
/// The controller reads the points (Refresh: the load, a reload and the
/// retry), sums them by event, and keeps a load state in which a failed reload
/// keeps the points shown, and only a failure with nothing shown is a failure;
/// the store draws its snapshots.
@MainActor
class AccountPointsStore: ObservableObject {
    
    var api: SdkApi?
    
    @Published private(set) var netPoints: Double = 0
    @Published private(set) var providingPoints: Double = 0
    @Published private(set) var multiplierPoints: Double = 0
    @Published private(set) var referralPoints: Double = 0
    @Published private(set) var reliabilityPoints: Double = 0
    
    /// a read is out (the controller's refreshing)
    @Published private(set) var isLoading: Bool = false
    /// the controller's load state (an SdkAccountPointsLoad*): loaded once a
    /// read answered, 0 points included, and kept when a later one fails;
    /// failed only with nothing loaded
    @Published private(set) var loadState: String = SdkAccountPointsLoadLoading

    /// what the points sections show (SectionLoad)
    var load: SectionLoad {
        switch loadState {
        case SdkAccountPointsLoadLoaded:
            return .loaded
        case SdkAccountPointsLoadFailed:
            return .failed
        default:
            return .loading
        }
    }

    /// the sdk's controller on the api, or, built with `fetchAccountPoints`,
    /// a stand-in that answers as it does; none without either
    private let controller: AccountPointsController?
    
    init(api: SdkApi?, fetchAccountPoints: (() async throws -> SdkAccountPointsResult)? = nil) {
        self.api = api
        if let fetchAccountPoints {
            controller = FetchingAccountPointsController(fetch: fetchAccountPoints)
        } else if let api {
            controller = SdkAccountPointsController(api: api)
        } else {
            controller = nil
        }
        controller?.onSnapshot = { [weak self] snapshot in
            self?.draw(snapshot)
        }
        if let controller {
            draw(controller.snapshot)
        }
        
        // a store built with `fetchAccountPoints` is read by its caller
        if fetchAccountPoints == nil {
            Task {
                await self.fetchAccountPoints()
            }
        }
        
    }
    
    /// a payment's points, the controller's
    func netPointsByPaymentId(_ paymentId: SdkId?) -> Double {
        controller?.paymentPoints(paymentId)?.net ?? 0
    }
    
    // for example, all reliability points for this payment
    func sumEventPointsByPaymentId(event: AccountPointEvent, paymentId: SdkId?) -> Double {
        guard let sums = controller?.paymentPoints(paymentId) else {
            return 0
        }
        return event.points(sums)
    }
    
    /// Reads the points again, the controller's Refresh (the load, a reload
    /// and the retry), and returns once the read ends.
    func fetchAccountPoints() async {
        guard let controller else {
            // no api: nothing can be read, so the sections show the failure
            // rather than 0, the sdk's rule
            loadState = SdkAccountPointsLoadAfterRead(loadState, false)
            return
        }
        await controller.refresh()
    }

    private func draw(_ snapshot: AccountPointsSnapshotInfo) {
        netPoints = snapshot.net
        providingPoints = snapshot.payout
        referralPoints = snapshot.linkedAccount
        multiplierPoints = snapshot.multiplier
        reliabilityPoints = snapshot.reliability
        loadState = snapshot.loadState
        isLoading = snapshot.refreshing
    }

}

/// The sdk's AccountPointsSnapshot as plain data.
struct AccountPointsSnapshotInfo: Equatable {
    var loadState: String = SdkAccountPointsLoadLoading
    var refreshing = false
    var net: Double = 0
    var payout: Double = 0
    var linkedAccount: Double = 0
    var multiplier: Double = 0
    var reliability: Double = 0

    static func of(_ snapshot: SdkAccountPointsSnapshot?) -> AccountPointsSnapshotInfo {
        guard let snapshot else {
            return AccountPointsSnapshotInfo()
        }
        return AccountPointsSnapshotInfo(
            loadState: snapshot.loadState,
            refreshing: snapshot.refreshing,
            net: snapshot.net,
            payout: snapshot.payout,
            linkedAccount: snapshot.linkedAccount,
            multiplier: snapshot.multiplier,
            reliability: snapshot.reliability
        )
    }
}

/// What the store draws its points from: the sdk's AccountPointsViewController
/// (SdkAccountPointsController), or, in tests, a stand-in on the sdk's own
/// rules (FetchingAccountPointsController).
@MainActor
protocol AccountPointsController: AnyObject {
    var snapshot: AccountPointsSnapshotInfo { get }
    /// hears each change of the snapshot, on the main actor
    var onSnapshot: ((AccountPointsSnapshotInfo) -> Void)? { get set }
    /// the controller's Refresh; returns once the read ends
    func refresh() async
    func paymentPoints(_ paymentId: SdkId?) -> SdkAccountPointsSums?
}

/// Hears each change of the sdk's account points snapshot, on an sdk thread.
private class AccountPointsSnapshotChangeListener: NSObject, SdkAccountPointsSnapshotListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func accountPointsSnapshotChanged(_ snapshot: SdkAccountPointsSnapshot?) {
        callback()
    }
}

/// The sdk's AccountPointsViewController, opened on the api and closed with
/// this.
@MainActor
final class SdkAccountPointsController: AccountPointsController {
    private let controller: SdkAccountPointsViewController?
    private var snapshotSub: SdkSubProtocol?
    /// the refreshes waiting for the read out to end
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var onSnapshot: ((AccountPointsSnapshotInfo) -> Void)?

    init(api: SdkApi) {
        let controller = api.openAccountPointsViewController()
        self.controller = controller
        // each change, heard on an sdk thread, is drawn on the main thread
        // from the snapshot as it is by then
        snapshotSub = controller?.add(AccountPointsSnapshotChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.changed()
                }
            }
        })
    }

    deinit {
        snapshotSub?.close()
        controller?.close()
    }

    var snapshot: AccountPointsSnapshotInfo {
        .of(controller?.getSnapshot())
    }

    func refresh() async {
        guard let controller else {
            return
        }
        controller.refresh()
        changed()
        guard snapshot.refreshing else {
            return
        }
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
        }
    }

    func paymentPoints(_ paymentId: SdkId?) -> SdkAccountPointsSums? {
        controller?.getPaymentPoints(paymentId)
    }

    private func changed() {
        let snapshot = self.snapshot
        onSnapshot?(snapshot)
        if !snapshot.refreshing {
            let ended = waiting
            waiting = []
            ended.forEach { $0.resume() }
        }
    }
}

/// A stand-in for the sdk's controller, for tests: it reads through `fetch`
/// and keeps its snapshot by the sdk's own rules (SdkAccountPointsSumsOf,
/// SdkAccountPointsPaymentSumsOf, SdkAccountPointsLoadAfterRead), one read at
/// a time, as the controller does.
@MainActor
final class FetchingAccountPointsController: AccountPointsController {
    private let fetch: () async throws -> SdkAccountPointsResult
    private var points: SdkAccountPointsList?
    private(set) var snapshot = AccountPointsSnapshotInfo()
    var onSnapshot: ((AccountPointsSnapshotInfo) -> Void)?

    init(fetch: @escaping () async throws -> SdkAccountPointsResult) {
        self.fetch = fetch
    }

    func refresh() async {
        if snapshot.refreshing {
            return
        }
        snapshot.refreshing = true
        // the retry after a failure loads again, as the controller's Refresh
        if snapshot.loadState == SdkAccountPointsLoadFailed {
            snapshot.loadState = SdkAccountPointsLoadLoading
        }
        onSnapshot?(snapshot)
        var answered = false
        if let result = try? await fetch() {
            let sums = SdkAccountPointsSumsOf(result.accountPoints)
            points = result.accountPoints
            snapshot.net = sums?.net ?? 0
            snapshot.payout = sums?.payout ?? 0
            snapshot.linkedAccount = sums?.linkedAccount ?? 0
            snapshot.multiplier = sums?.multiplier ?? 0
            snapshot.reliability = sums?.reliability ?? 0
            answered = true
        }
        snapshot.loadState = SdkAccountPointsLoadAfterRead(snapshot.loadState, answered)
        snapshot.refreshing = false
        onSnapshot?(snapshot)
    }

    func paymentPoints(_ paymentId: SdkId?) -> SdkAccountPointsSums? {
        SdkAccountPointsPaymentSumsOf(points, paymentId)
    }
}

/// The events the server records points for, each with its sum of the sdk's.
enum AccountPointEvent {
    case payout
    case payoutLinkedAccount
    case payoutMultiplier
    case payoutReliability

    func points(_ sums: SdkAccountPointsSums) -> Double {
        switch self {
        case .payout:
            return sums.payout
        case .payoutLinkedAccount:
            return sums.linkedAccount
        case .payoutMultiplier:
            return sums.multiplier
        case .payoutReliability:
            return sums.reliability
        }
    }
}
