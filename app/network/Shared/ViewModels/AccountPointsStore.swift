//
//  AccountPointsViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/05/29.
//

import Foundation
import URnetworkSdk

/// The account points the Account, Earnings and Refer screens show. The points
/// are read here (GET /account/points); their sums by event, the net and a
/// payment's points are the sdk's (AccountPointsSumsOf,
/// AccountPointsPaymentSumsOf), and so is the load rule: a failed reload keeps
/// the points shown, and only a failure with nothing shown is a failure
/// (AccountPointsLoadAfterRead; owner, 2026-12-08, through the coordinator:
/// account points join the earnings work in the sdk). The sdk's
/// AccountPointsViewController holds the same pieces.
@MainActor
class AccountPointsStore: ObservableObject {
    
    var api: SdkApi?
    /// the last answer's points, for a payment's points
    private var points: SdkAccountPointsList?
    
    @Published private(set) var netPoints: Double = 0
    @Published private(set) var providingPoints: Double = 0
    @Published private(set) var multiplierPoints: Double = 0
    @Published private(set) var referralPoints: Double = 0
    @Published private(set) var reliabilityPoints: Double = 0
    
    @Published private(set) var isLoading: Bool = false
    /// the sdk's load state (an SdkAccountPointsLoad*): loaded once a fetch
    /// answered, 0 points included, and kept when a later one fails; failed
    /// only with nothing loaded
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

    /// replaces the api call; a store built with one is fetched by its caller
    private let fetchOverride: (() async throws -> SdkAccountPointsResult)?
    
    
    init(api: SdkApi?, fetchAccountPoints: (() async throws -> SdkAccountPointsResult)? = nil) {
        self.api = api
        self.fetchOverride = fetchAccountPoints
        
        if fetchAccountPoints == nil {
            Task {
                await self.fetchAccountPoints()
            }
        }
        
    }
    
    /// a payment's points, the sdk's sum
    func netPointsByPaymentId(_ paymentId: SdkId?) -> Double {
        SdkAccountPointsPaymentSumsOf(points, paymentId)?.net ?? 0
    }
    
    // for example, all reliability points for this payment
    func sumEventPointsByPaymentId(event: AccountPointEvent, paymentId: SdkId?) -> Double {
        guard let sums = SdkAccountPointsPaymentSumsOf(points, paymentId) else {
            return 0
        }
        return event.points(sums)
    }
    
    
    func fetchAccountPoints() async {
        
        if (isLoading) {
            return
        }
        
        self.isLoading = true
        
        do {
            
            let result: SdkAccountPointsResult
            if let fetchOverride {
                result = try await fetchOverride()
            } else {
                result = try await fetchFromApi()
            }
            
            // no list is no points yet, which is a real answer: the sdk's sums
            let sums = SdkAccountPointsSumsOf(result.accountPoints)
            self.points = result.accountPoints
            self.netPoints = sums?.net ?? 0
            self.providingPoints = sums?.payout ?? 0
            self.referralPoints = sums?.linkedAccount ?? 0
            self.multiplierPoints = sums?.multiplier ?? 0
            self.reliabilityPoints = sums?.reliability ?? 0

            self.loadState = SdkAccountPointsLoadAfterRead(loadState, true)
            self.isLoading = false

        } catch(let error) {
            print("error fetching account points \(error)")
            // the sdk's rule: the points keep their last loaded values; with
            // none the sections show the failure instead of 0
            self.loadState = SdkAccountPointsLoadAfterRead(loadState, false)
            self.isLoading = false
        }

    }

    private func fetchFromApi() async throws -> SdkAccountPointsResult {
        try await withCheckedThrowingContinuation { continuation in

            let callback = GetAccountPointsCallback { result, err in

                if let err = err {
                    continuation.resume(throwing: err)
                    return
                }

                guard let result = result else {
                    continuation.resume(throwing: GetAccountPointsError.resultEmpty)
                    return
                }

                continuation.resume(returning: result)

            }

            guard let api = self.api else {
                continuation.resume(throwing: GetAccountPointsError.resultEmpty)
                return
            }
            api.getAccountPoints(callback)
        }
    }

}

private class GetAccountPointsCallback: SdkCallback<SdkAccountPointsResult, SdkGetAccountPointsCallbackProtocol>, SdkGetAccountPointsCallbackProtocol {
    func result(_ result: SdkAccountPointsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

enum GetAccountPointsError: Error {
    case resultError(message: String)
    case resultEmpty
    case unknown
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
