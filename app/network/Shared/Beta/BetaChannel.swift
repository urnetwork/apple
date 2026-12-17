//
//  BetaChannel.swift
//  URnetwork
//
//  Whether this build is the Burner and Bot beta's TestFlight build, and so
//  may show anything about the beta (mmm/SIDECAR-BETA.md §8 and §9; the
//  beta handoff's §4.6, design/sidecar-beta/HANDOFF.md). Two conditions,
//  both required:
//
//  - the test-channel switch: the compile flag URNETWORK_TEST_CHANNEL, off by
//    default. The release program ships one binary to TestFlight and to the
//    App Store, so only a second artifact built with the switch on can tell
//    the two apart (QD-1902). Without it the build is the production build
//    and shows nothing about the beta (owner decision Q15). Build the test
//    artifact with
//    `xcodebuild ... SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) URNETWORK_TEST_CHANNEL'`.
//  - the store environment, read at run time, must be the sandbox: TestFlight
//    runs builds in StoreKit's sandbox. The switch alone is not enough, and
//    neither is the environment alone: App Review runs a store candidate with
//    a sandbox receipt, so a sandbox check by itself would show the beta to
//    the App Store reviewer (Apple 2.2; the 2.2 risk Q15 avoids).
//
//  The direct-download Mac build (Developer ID, Stripe) is never the beta's
//  build: its updater skips prereleases, and Mac members use the TestFlight
//  (Mac App Store) build or ur.io/app (spec §9).
//
//  The account decides whether Burner and Bot turn on, not the build (Q1):
//  this only decides whether the build may show the beta's screens at all.
//

import Foundation
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif

/// The StoreKit environment the app runs in, as AppTransaction reports it.
/// `unknown` is every answer that is not one of StoreKit's three: no app
/// transaction, an unverified one, an error, or a build without StoreKit.
enum BetaStoreEnvironment: Equatable {
    case production
    case sandbox
    case xcode
    case unknown
}

enum BetaChannel {

    /// The test-channel switch, compiled in. Off unless the build passed
    /// URNETWORK_TEST_CHANNEL; this is the one place that reads the flag.
    static let testChannelBuild: Bool = {
        #if URNETWORK_TEST_CHANNEL
        return true
        #else
        return false
        #endif
    }()

    /// The rule: the switch on, a StoreKit build, and the sandbox environment.
    /// Everything else, the Xcode environment and an unknown one included,
    /// shows nothing (fails closed).
    static func showsBeta(
        testChannelBuild: Bool,
        distribution: BillingDistribution,
        environment: BetaStoreEnvironment
    ) -> Bool {
        guard testChannelBuild else { return false }
        guard distribution == .appStore else { return false }
        return environment == .sandbox
    }

    /// The store environment from StoreKit's app transaction. Only asked in a
    /// build with the switch on (BetaChannelGate), so a production build never
    /// reads it.
    nonisolated static func storeEnvironment() async -> BetaStoreEnvironment {
        #if DIRECT_DOWNLOAD
        return .unknown
        #else
        do {
            let result = try await AppTransaction.shared
            switch result {
            case .verified(let transaction):
                return environment(transaction.environment)
            case .unverified:
                // a transaction StoreKit could not verify proves nothing
                return .unknown
            }
        } catch {
            return .unknown
        }
        #endif
    }

    #if !DIRECT_DOWNLOAD
    static func environment(_ environment: AppStore.Environment) -> BetaStoreEnvironment {
        switch environment {
        case .production: return .production
        case .sandbox: return .sandbox
        case .xcode: return .xcode
        default: return .unknown
        }
    }
    #endif
}

/**
 * The build's answer, read once per launch: whether the beta's screens may
 * show here (BetaChannel.showsBeta). Account › Beta's row and screen read it.
 * Until StoreKit answers, and in every build without the switch, it is false.
 */
@MainActor
final class BetaChannelGate: ObservableObject {

    static let shared = BetaChannelGate()

    @Published private(set) var showsBeta: Bool = false

    private let testChannelBuild: Bool
    private let distribution: BillingDistribution
    private let readEnvironment: () async -> BetaStoreEnvironment
    private var resolving: Task<Void, Never>?

    init(
        testChannelBuild: Bool = BetaChannel.testChannelBuild,
        distribution: BillingDistribution = .current,
        readEnvironment: @escaping () async -> BetaStoreEnvironment = BetaChannel.storeEnvironment
    ) {
        self.testChannelBuild = testChannelBuild
        self.distribution = distribution
        self.readEnvironment = readEnvironment
    }

    /// Reads the environment once. A build without the switch, or the direct
    /// download, never asks StoreKit and stays false.
    func resolve() {
        guard resolving == nil else { return }
        guard testChannelBuild, distribution == .appStore else { return }
        let readEnvironment = self.readEnvironment
        resolving = Task { [weak self] in
            let environment = await readEnvironment()
            guard let self else { return }
            let shows = BetaChannel.showsBeta(
                testChannelBuild: self.testChannelBuild,
                distribution: self.distribution,
                environment: environment
            )
            if shows != self.showsBeta {
                self.showsBeta = shows
            }
        }
    }

    /// Waits for the read resolve() started; for tests.
    func settled() async {
        await resolving?.value
    }
}
