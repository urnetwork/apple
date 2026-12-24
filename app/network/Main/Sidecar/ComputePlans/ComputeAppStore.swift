//
//  ComputeAppStore.swift
//  URnetwork
//
//  The compute plans and the Team plan in the App Store. A purchase is made for
//  one network, and its transaction stays unfinished until the server answered
//  for it, so the App Store itself keeps the proof over a restart.
//

#if !DIRECT_DOWNLOAD

import Foundation
import StoreKit
import URnetworkSdk

struct ComputeAppStore: ComputeStore {
    /// What is sold together: one page's products, whose ids start alike.
    enum Family: String {
        /// "compute.mini.monthly"
        case compute = "compute."
        /// "team.seats3.yearly"
        case team = "team."

        func has(_ productId: String) -> Bool {
            productId.hasPrefix(rawValue)
        }

        /// The period that the page says of the product, nil for one that it
        /// has no words for.
        func period(of productId: String) -> Product.SubscriptionPeriod.Unit? {
            if productId.hasSuffix(".monthly") {
                return .month
            }
            return self == .team && productId.hasSuffix(".yearly") ? .year : nil
        }
    }

    private static let marketId = "app_store"

    let family: Family

    func read(_ productIds: [String]) async -> ComputeStoreRead? {
        guard let products = try? await Product.products(for: productIds) else { return nil }
        var read = ComputeStoreRead()
        for product in products where isAsSaid(product) {
            read.products.append(.init(id: product.id, price: product.displayPrice))
        }
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, transaction.revocationDate == nil,
                  productIds.contains(transaction.productID) else { continue }
            read.subscriptions.append(.init(
                productId: transaction.productID,
                accountId: transaction.appAccountToken?.uuidString.lowercased() ?? ""
            ))
        }
        return read
    }

    func buy(_ productId: String, accountId: String) async -> ComputeStoreOutcome {
        // without a network to buy it for nobody would ever get it
        guard let network = UUID(uuidString: accountId),
              let product = try? await Product.products(for: [productId]).first else { return .failed }
        do {
            switch try await product.purchase(options: [.appAccountToken(network)]) {
            case .success(let result):
                guard case .verified(let transaction) = result else { return .unknown }
                return .bought(Self.proof(transaction, result.jwsRepresentation))
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .unknown
            }
        } catch is Product.PurchaseError {
            // refused before anything was charged
            return .failed
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch StoreKitError.notAvailableInStorefront, StoreKitError.notEntitled {
            return .failed
        } catch {
            return .unknown
        }
    }

    func proofs() async -> [ComputeStoreProof] {
        var proofs: [ComputeStoreProof] = []
        for await result in Transaction.unfinished {
            if case .verified(let transaction) = result, family.has(transaction.productID) {
                proofs.append(Self.proof(transaction, result.jwsRepresentation))
            }
        }
        return proofs
    }

    func finish(_ proofId: String) async {
        for await result in Transaction.unfinished {
            if case .verified(let transaction) = result, String(transaction.id) == proofId {
                await transaction.finish()
            }
        }
    }

    /// Only what renews each month, or each year where its id says so, at one
    /// price: any other is not what the page says.
    private func isAsSaid(_ product: Product) -> Bool {
        guard let subscription = product.subscription, let unit = family.period(of: product.id) else { return false }
        return subscription.subscriptionPeriod.unit == unit && subscription.subscriptionPeriod.value == 1
            && subscription.introductoryOffer == nil
    }

    private static func proof(_ transaction: Transaction, _ jws: String) -> ComputeStoreProof {
        let json = (try? JSONEncoder().encode(["signed_transaction": jws])).map { String(decoding: $0, as: UTF8.self) }
        return ComputeStoreProof(
            id: String(transaction.id), marketId: marketId, productId: transaction.productID, json: json ?? ""
        )
    }
}

#endif
