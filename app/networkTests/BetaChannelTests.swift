import Foundation
import Testing
@testable import URnetwork

/**
 * The beta's TestFlight build shows the beta only with the test-channel
 * switch on and StoreKit's sandbox environment (QD-1902; owner decision
 * Q15: the App Store build says nothing about the beta). Either alone is not
 * enough: App Review runs a store candidate with a sandbox receipt.
 */
struct BetaChannelTests {

    /// Only the explicit test-channel build enables the switch (QD-1902).
    @Test func theSwitchIsOffByDefault() {
        #if URNETWORK_TEST_CHANNEL
        #expect(BetaChannel.testChannelBuild == true)
        #else
        #expect(BetaChannel.testChannelBuild == false)
        #endif
    }

    @Test func theSwitchOffShowsNothingInAnyEnvironment() {
        for environment in [BetaStoreEnvironment.production, .sandbox, .xcode, .unknown] {
            #expect(!BetaChannel.showsBeta(testChannelBuild: false, distribution: .appStore, environment: environment))
        }
    }

    @Test func theSwitchOnWithTheProductionEnvironmentShowsNothing() {
        #expect(!BetaChannel.showsBeta(testChannelBuild: true, distribution: .appStore, environment: .production))
    }

    @Test func theSwitchOnInTheSandboxShowsTheBeta() {
        #expect(BetaChannel.showsBeta(testChannelBuild: true, distribution: .appStore, environment: .sandbox))
    }

    @Test func anXcodeOrUnknownEnvironmentShowsNothing() {
        #expect(!BetaChannel.showsBeta(testChannelBuild: true, distribution: .appStore, environment: .xcode))
        #expect(!BetaChannel.showsBeta(testChannelBuild: true, distribution: .appStore, environment: .unknown))
    }

    @Test func theDirectDownloadNeverShowsTheBeta() {
        #expect(!BetaChannel.showsBeta(testChannelBuild: true, distribution: .direct, environment: .sandbox))
    }

    @MainActor
    @Test func aProductionBuildNeverAsksStoreKit() async {
        var asked = 0
        let gate = BetaChannelGate(testChannelBuild: false, distribution: .appStore, readEnvironment: {
            asked += 1
            return .sandbox
        })
        gate.resolve()
        await gate.settled()
        #expect(asked == 0)
        #expect(!gate.showsBeta)
    }

    @MainActor
    @Test func theGateOpensForTheSwitchInTheSandbox() async {
        let gate = BetaChannelGate(testChannelBuild: true, distribution: .appStore, readEnvironment: { .sandbox })
        #expect(!gate.showsBeta)
        gate.resolve()
        await gate.settled()
        #expect(gate.showsBeta)
    }

    @MainActor
    @Test func theGateStaysClosedForTheSwitchInProduction() async {
        let gate = BetaChannelGate(testChannelBuild: true, distribution: .appStore, readEnvironment: { .production })
        gate.resolve()
        await gate.settled()
        #expect(!gate.showsBeta)
    }

    @MainActor
    @Test func theGateReadsTheEnvironmentOnce() async {
        var asked = 0
        let gate = BetaChannelGate(testChannelBuild: true, distribution: .appStore, readEnvironment: {
            asked += 1
            return .sandbox
        })
        gate.resolve()
        gate.resolve()
        await gate.settled()
        gate.resolve()
        #expect(asked == 1)
    }
}
