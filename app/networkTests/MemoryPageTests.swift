//
//  MemoryPageTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/** What the Bot remembers (DESIGN-UI T30), and its switch there and on T31. */
struct MemoryPageTests {

    private func screen(_ body: KitBody, hasNoVault: Bool = false) -> MemoryScreen {
        var screen = MemoryScreen()
        screen.shown = KitShown(body: body)
        screen.hasNoVault = hasNoVault
        return screen
    }

    @Test func theSwitchIsThereOnlyWhereItIsKnownToBeOnOrOff() {
        #expect(screen(.content).hasSwitch)
        #expect(screen(.empty).hasSwitch)
        // nothing was recorded yet
        #expect(!screen(.empty, hasNoVault: true).hasSwitch)
        for body in [KitBody.skeleton, .failed, .locked, .unavailable, .notAllowed] {
            #expect(!screen(body).hasSwitch)
        }
    }

    @Test func memoryThatIsStillOnAnotherDeviceIsNotSaidToBeEmpty() {
        let waiting = MemoryWords.unread(SdkSidecarMemoryWaitingForDevice)
        #expect(waiting == sidecarText("plans_waiting_for_copy"))
        #expect(waiting != sidecarText("amp_nothing_remembered"))
        #expect(MemoryWords.unread("") != waiting)
    }
}
