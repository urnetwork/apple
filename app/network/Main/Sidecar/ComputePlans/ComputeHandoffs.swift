//
//  ComputeHandoffs.swift
//  URnetwork
//
//  What the plan sheets' controller asks of the app: the store's products and
//  its sheet, a payment's page, and what the server is done with. Each is done
//  once and answered. A store that is gone or fails is an answer too, so no
//  press waits for nothing, and how a payment ended is never guessed.
//

import Foundation
import URnetworkSdk

/// What the handoffs need of the controller, apart so that a test can stand
/// for it.
protocol ComputeHandoffTarget {
    /// Whether the caller is the one to do it: true once.
    func take(_ handoffId: Int64) -> Bool
    func done(_ handoffId: Int64, kindId: String, outcomeId: String)
    func product(_ handoffId: Int64, id: String, price: String)
    func subscription(_ handoffId: Int64, productId: String, accountId: String)
    func report(_ proof: ComputeStoreProof)
}

/// A store's proof of a purchase. `id` says nothing of what is in it.
struct ComputeStoreProof {
    let id: String
    let marketId: String
    let productId: String
    /// the sdk's StorePurchase
    let json: String
}

/// How a store's sheet ended.
enum ComputeStoreOutcome {
    case bought(ComputeStoreProof)
    case cancelled
    /// somebody has to approve it
    case pending
    /// nothing was bought
    case failed
    /// it went away without an answer
    case unknown

    var id: String {
        switch self {
        case .bought: return SdkSidecarComputeOutcomeDone
        case .cancelled: return SdkSidecarComputeOutcomeCancelled
        case .pending: return SdkSidecarComputeOutcomePending
        case .failed: return SdkSidecarComputeOutcomeFailed
        case .unknown: return SdkSidecarComputeOutcomeUnknown
        }
    }
}

struct ComputeStoreRead {
    struct Product {
        let id: String
        /// a month's, in the store's own words
        let price: String
    }

    struct Subscription {
        let productId: String
        /// the network it was bought for, "" where the store doesn't say
        let accountId: String
    }

    var products: [Product] = []
    var subscriptions: [Subscription] = []
}

/// The store of a build that sells through one. What may be bought, for whom
/// and what is said of it is the sdk's controller's.
protocol ComputeStore: Sendable {
    /// Nil when the store didn't answer.
    func read(_ productIds: [String]) async -> ComputeStoreRead?
    /// Opens the store's sheet, for the network given, and waits for it.
    func buy(_ productId: String, accountId: String) async -> ComputeStoreOutcome
    /// The purchases that the server hasn't answered for, of earlier starts
    /// too.
    func proofs() async -> [ComputeStoreProof]
    /// The server is done with it: the store is told.
    func finish(_ proofId: String) async
}

struct ComputeHandoffs {
    let target: ComputeHandoffTarget
    let store: ComputeStore?
    let productIds: [String]
    let app: ComputePlans.App

    /// Does one that was taken.
    func run(_ handoff: ComputePlansScreen.Handoff) async {
        switch handoff.kindId {
        case SdkSidecarComputeHandoffReadStore:
            let read = await store?.read(productIds)
            read?.products.forEach { target.product(handoff.id, id: $0.id, price: $0.price) }
            read?.subscriptions.forEach {
                target.subscription(handoff.id, productId: $0.productId, accountId: $0.accountId)
            }
            done(handoff, read == nil ? SdkSidecarComputeOutcomeFailed : SdkSidecarComputeOutcomeDone)
        case SdkSidecarComputeHandoffBuyInStore:
            // nobody bought anything where the store was not opened
            var outcome = store == nil ? ComputeStoreOutcome.failed : .cancelled
            if let store {
                await app.reachingStore {
                    outcome = await store.buy(handoff.productId, accountId: handoff.accountId)
                }
            }
            // the purchase first: how the sheet ended means nothing once it is
            // paid
            if case .bought(let proof) = outcome {
                target.report(proof)
            }
            done(handoff, outcome.id)
        case SdkSidecarComputeHandoffOpenUrl:
            var isOpened = false
            if let url = URL(string: handoff.url), url.scheme == "https" {
                // only ur.io's page of the subscription gets the code
                let isSubscription = handoff.url == SdkSidecarComputeWebSubscriptionUrl
                isOpened = await app.openPage(isSubscription ? await app.signedInPage() : url)
            }
            done(handoff, isOpened ? SdkSidecarComputeOutcomeDone : SdkSidecarComputeOutcomeFailed)
        case SdkSidecarComputeHandoffCheckGuest:
            // answered by what is read
            await MainActor.run { app.checkGuest() }
        case SdkSidecarComputeHandoffFinish, SdkSidecarComputeHandoffAcknowledge, SdkSidecarComputeHandoffForget:
            await store?.finish(handoff.proofId)
        default:
            break
        }
    }

    private func done(_ handoff: ComputePlansScreen.Handoff, _ outcomeId: String) {
        target.done(handoff.id, kindId: handoff.kindId, outcomeId: outcomeId)
    }
}
