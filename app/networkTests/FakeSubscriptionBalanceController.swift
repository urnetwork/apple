//
//  FakeSubscriptionBalanceController.swift
//  networkTests
//
//  The sdk's SubscriptionBalanceViewController as the view model tests drive
//  it (SubscriptionBalanceControlling): every call is recorded, a read loads
//  what `read` answers (an api mock's balance, or nothing), and a test sends
//  the confirmation states itself. Nothing here polls, waits or reads a clock.
//

import Foundation
import URnetworkSdk
@testable import URnetwork

@MainActor
final class FakeSubscriptionBalanceController: SubscriptionBalanceControlling {

    enum Call: Equatable {
        case start
        case stop
        case setForeground(Bool)
        case setStorefrontCountry(String)
        case refresh
        case startPlanPurchaseConfirmation
        case startPurchaseConfirmation
        case cancelPurchaseConfirmation
        case clearPurchaseConfirmation
    }

    var onBalance: ((SdkSubscriptionBalanceResult) -> Void)?
    var onFetchFailed: ((String) -> Void)?
    var onConfirmationStateChanged: ((String) -> Void)?

    var calls: [Call] = []
    /// The storefront the reads send (setStorefrontCountry).
    private(set) var storefrontCountry: String?
    /// What a read loads, given the storefront; nil, or a throw, fails it.
    var read: (String?) async throws -> SdkSubscriptionBalanceResult?

    init(read: @escaping (String?) async throws -> SdkSubscriptionBalanceResult? = { _ in nil }) {
        self.read = read
    }

    /// Reads load what the api mock answers for the storefront.
    convenience init(urApiService: UrApiServiceProtocol) {
        self.init(read: { storefrontCountry in
            try await urApiService.fetchSubscriptionBalance(storefrontCountry: storefrontCountry)
        })
    }

    func start() { calls.append(.start) }
    func stop() { calls.append(.stop) }
    func setForeground(_ foreground: Bool) { calls.append(.setForeground(foreground)) }

    func setStorefrontCountry(_ country: String) {
        calls.append(.setStorefrontCountry(country))
        storefrontCountry = country
    }

    func refresh() async -> Bool {
        calls.append(.refresh)
        do {
            guard let result = try await read(storefrontCountry) else {
                onFetchFailed?("no balance")
                return false
            }
            onBalance?(result)
            return true
        } catch {
            onFetchFailed?("\(error)")
            return false
        }
    }

    func startPlanPurchaseConfirmation() { calls.append(.startPlanPurchaseConfirmation) }
    func startPurchaseConfirmation() { calls.append(.startPurchaseConfirmation) }
    func cancelPurchaseConfirmation() { calls.append(.cancelPurchaseConfirmation) }
    func clearPurchaseConfirmation() { calls.append(.clearPurchaseConfirmation) }

    /// A confirmation state, as the sdk's listener delivers it.
    func emit(_ state: String) {
        onConfirmationStateChanged?(state)
    }
}
