//
//  PrivacyTiersTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// Who can read what a model is given, in words (DESIGN-UI T86). Which tier a
/// thing is in is the core's to say.
struct PrivacyTiersTests {

    @Test func eachTierHasItsPill() {
        #expect(ModelTierWords.pill(SdkSidecarModelTierEnterprise)
            == KitPill(words: sidecarText("model_tier_enterprise"), tone: .good))
        #expect(ModelTierWords.pill(SdkSidecarModelTierLight)
            == KitPill(words: sidecarText("model_tier_light"), tone: .plain))
        #expect(ModelTierWords.pill(SdkSidecarModelTierNotPrivate)
            == KitPill(words: sidecarText("model_tier_not_private"), tone: .quiet))
    }

    @Test func aTierThatIsntKnownHasNone() {
        // nothing here works one out, so an app that is older says nothing
        #expect(ModelTierWords.pill("") == nil)
        #expect(ModelTierWords.pill("new_tier") == nil)
    }

    @Test func tiersThatAreOffAreCounted() {
        #expect(ModelTierWords.offCount(0) == nil)
        #expect(ModelTierWords.offCount(2) == sidecarText("model_tiers_off_count", 2))
    }

    private func tier(lockId: String, lockedBy: String = "") -> ModelTiersScreen.Tier {
        .init(
            id: "light", tierId: SdkSidecarModelTierLight, text: "", isOn: true, canChange: lockId.isEmpty,
            isChanging: false, lockId: lockId, lockedBy: lockedBy, companies: []
        )
    }

    @Test func aSwitchThatCantBeMovedSaysWhy() {
        #expect(ModelTierWords.lock(tier(lockId: "")) == nil)
        #expect(ModelTierWords.lock(tier(lockId: SdkSidecarModelTierLockLast)) == sidecarText("model_tiers_last"))
        #expect(ModelTierWords.lock(tier(lockId: "admin")) == sidecarText("model_tiers_admin_off_unnamed"))
        #expect(ModelTierWords.lock(tier(lockId: "admin", lockedBy: "Dana"))?.contains("Dana") == true)
    }

    @Test func acceptingAgreesToAllThatThePageSays() {
        var screen = ModelTiersScreen()
        screen.textVersion = 4
        screen.title = "Who can read your work"
        screen.tiers = [tier(lockId: "")]
        let asked = screen.asked
        screen.note = "Mail, calendar and files"
        #expect(screen.asked != asked)
    }
}
