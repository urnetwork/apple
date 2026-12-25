//
//  LoginEndTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// "Done with this login" (DESIGN-UI D-UI-165): what the button does, and why a
/// step wasn't done.
struct LoginEndTests {

    private func end(burn: String = SdkSidecarMailEndWaiting, task: String = SdkSidecarMailTaskNone) -> LoginEnd {
        var state = BurnerTask()
        state.state = task
        return .init(
            loginId: "login", version: 1, shown: KitShown.loading, site: "shop.example", siteUrl: "",
            address: "shop@example.com", keptFor: ["Forum", "News"], canEnd: true,
            unsubscribe: SdkSidecarMailEndWaiting, burn: burn, trash: SdkSidecarMailEndWaiting, reasonId: "", task: state
        )
    }

    @Test func theButtonSaysAllThatItDoes() {
        #expect(LoginEndWords.button(end()) == sidecarText("burner_end_confirm"))
        #expect(LoginEndWords.button(end(task: SdkSidecarMailTaskRunning)) == sidecarText("burner_end_confirm"))
        // the address stays: other logins use it
        #expect(LoginEndWords.button(end(burn: SdkSidecarMailEndSkipped)) == sidecarText("burner_end_confirm_kept"))
    }

    @Test func anActThatStoppedGoesOnWithWhatIsLeft() {
        #expect(LoginEndWords.button(end(task: SdkSidecarMailTaskRefused)) == String(localized: "Try again"))
        #expect(LoginEndWords.button(end(task: SdkSidecarMailTaskUnknown)) == String(localized: "Try again"))
    }

    @Test func whyTheListsWerentLeft() {
        #expect(LoginEndWords.failure(SdkSidecarMailEndReasonNoAnswer)
            == sidecarText("burner_end_unsubscribe_no_answer"))
        #expect(LoginEndWords.failure(SdkSidecarMailEndReasonOffline) == sidecarText("burner_end_unsubscribe_offline"))
        #expect(LoginEndWords.failure(SdkSidecarMailEndReasonRefused) == sidecarText("burner_end_unsubscribe_refused"))
    }

    @Test func theLoginsThatKeepTheAddressAreNamed() {
        let kept = LoginEndWords.kept(end())
        #expect(kept.contains("shop@example.com"))
        #expect(kept.contains("Forum"))
        #expect(kept.contains("News"))
    }

    @Test func aLoginIsNeverPrinted() {
        #expect(!String(describing: end()).contains("example"))
        #expect(!String(reflecting: end()).contains("example"))
    }
}
