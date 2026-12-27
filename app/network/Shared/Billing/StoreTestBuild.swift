//
//  StoreTestBuild.swift
//  URnetwork
//
//  Whether this is the store's test build (TestFlight), which sells nothing:
//  the pages of the plans for Burner and Bot and of the compute balance are
//  told so. Two conditions, both required:
//
//  - the compile flag URNETWORK_TEST_CHANNEL, off by default. The release
//    program ships one binary to TestFlight and to the App Store, so only a
//    second artifact built with the switch on can tell the two apart
//    (QD-1902). Build it with
//    `xcodebuild ... SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) URNETWORK_TEST_CHANNEL'`.
//  - the store environment, read at run time, must be the sandbox: TestFlight
//    runs builds in StoreKit's sandbox. Neither is enough alone: App Review
//    runs a store candidate with a sandbox receipt, and has to see its plans.
//
//  The direct-download Mac build (Developer ID, Stripe) is never one: its
//  updater skips prereleases.
//

import Foundation
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif

/// Read once per launch, by the first page that asks. Until StoreKit answers,
/// and in every build without the switch, it is off.
@MainActor
final class StoreTestBuild: ObservableObject {

    static let shared: StoreTestBuild = {
        let build = StoreTestBuild()
        build.resolve()
        return build
    }()

    /// The StoreKit environment the app runs in, as AppTransaction reports it.
    /// `unknown` is every answer that is not one of StoreKit's three: no app
    /// transaction, an unverified one, an error, or a build without StoreKit.
    enum Environment: Equatable {
        case production
        case sandbox
        case xcode
        case unknown
    }

    /// The switch, compiled in. This is the one place that reads the flag.
    nonisolated static let isTestChannel: Bool = {
        #if URNETWORK_TEST_CHANNEL
        return true
        #else
        return false
        #endif
    }()

    @Published private(set) var isOn = false

    private let isTestChannel: Bool
    private let distribution: BillingDistribution
    private let readEnvironment: () async -> Environment
    private var resolving: Task<Void, Never>?

    init(
        isTestChannel: Bool = StoreTestBuild.isTestChannel,
        distribution: BillingDistribution = .current,
        readEnvironment: @escaping () async -> Environment = StoreTestBuild.storeEnvironment
    ) {
        self.isTestChannel = isTestChannel
        self.distribution = distribution
        self.readEnvironment = readEnvironment
    }

    /// Reads the environment once. A build without the switch, or the direct
    /// download, never asks StoreKit and stays off.
    func resolve() {
        guard resolving == nil else { return }
        guard isTestChannel, distribution == .appStore else { return }
        let readEnvironment = self.readEnvironment
        resolving = Task { [weak self] in
            let environment = await readEnvironment()
            guard let self, environment == .sandbox else { return }
            self.isOn = true
        }
    }

    /// Waits for the read resolve() started; for tests.
    func settled() async {
        await resolving?.value
    }

    nonisolated static func storeEnvironment() async -> Environment {
        #if DIRECT_DOWNLOAD
        return .unknown
        #else
        // a transaction StoreKit could not verify proves nothing
        guard case .verified(let transaction)? = try? await AppTransaction.shared else { return .unknown }
        switch transaction.environment {
        case .production: return .production
        case .sandbox: return .sandbox
        case .xcode: return .xcode
        default: return .unknown
        }
        #endif
    }
}
