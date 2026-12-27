import Foundation
import Testing
@testable import URnetwork

/// A store's test build sells nothing. Only the switch and StoreKit's sandbox
/// together make one (QD-1902): App Review runs a store candidate with a
/// sandbox receipt, and has to see its plans.
@MainActor
struct StoreTestBuildTests {

    @Test func theSwitchIsOffByDefault() {
        #if URNETWORK_TEST_CHANNEL
        #expect(StoreTestBuild.isTestChannel)
        #else
        #expect(!StoreTestBuild.isTestChannel)
        #endif
    }

    @Test func theSwitchInTheSandboxIsATestBuild() async {
        let build = StoreTestBuild(isTestChannel: true, distribution: .appStore, readEnvironment: { .sandbox })
        #expect(!build.isOn)
        build.resolve()
        await build.settled()
        #expect(build.isOn)
    }

    @Test func theSwitchAnywhereElseIsNone() async {
        for environment in [StoreTestBuild.Environment.production, .xcode, .unknown] {
            let build = StoreTestBuild(isTestChannel: true, distribution: .appStore, readEnvironment: { environment })
            build.resolve()
            await build.settled()
            #expect(!build.isOn)
        }
    }

    @Test func aProductionBuildAndTheDirectDownloadNeverAskStoreKit() async {
        var asked = 0
        for (isTestChannel, distribution) in [(false, BillingDistribution.appStore), (true, .direct)] {
            let build = StoreTestBuild(isTestChannel: isTestChannel, distribution: distribution, readEnvironment: {
                asked += 1
                return .sandbox
            })
            build.resolve()
            await build.settled()
            #expect(!build.isOn)
        }
        #expect(asked == 0)
    }

    @Test func theEnvironmentIsReadOnce() async {
        var asked = 0
        let build = StoreTestBuild(isTestChannel: true, distribution: .appStore, readEnvironment: {
            asked += 1
            return .sandbox
        })
        build.resolve()
        build.resolve()
        await build.settled()
        build.resolve()
        #expect(asked == 1)
    }
}
