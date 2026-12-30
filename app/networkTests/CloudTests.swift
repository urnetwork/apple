//
//  CloudTests.swift
//  networkTests
//
//  What the pages of the person's own cloud machines say, and the keys that
//  the phone keeps for them (DESIGN-UI CL1 to CL10).
//

import CryptoKit
import Foundation
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

struct CloudTests {
    private func priced(accountName: String = "") -> CloudSetupScreen {
        var screen = CloudSetupScreen()
        screen.choice.cloudId = SdkSidecarCloudGoogle
        screen.accountName = accountName
        screen.price = .init(version: 1, monthlyMicros: 25_400_000, confidentialId: "")
        return screen
    }

    @Test func theButtonStandsUnderTheWholePriceAndWhoBillsIt() {
        let month = CloudWords.money(micros: 25_400_000)
        #expect(CloudWords.price(priced()) == sidecarText("cloud_price_about", month, sidecarText("cloud_google")))
        let billed = CloudWords.price(priced(accountName: "Work"))
        #expect(billed.contains(month))
        #expect(billed.contains("Work"))
    }

    @Test func whereThereIsNoPriceItIsSaidWhy() {
        var screen = CloudSetupScreen()
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_needs_region"))
        screen.choice.regionId = "us-east1"
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_reading"))
        screen.priceShown = KitShown(body: .failed, canRetry: true)
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_unread"))
        screen.price = CloudPrice(version: 1, monthlyMicros: 0, confidentialId: "")
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_unread"))
    }

    @Test func aRegionNobodyComparedHasNoPrice() {
        #expect(CloudWords.facts(CloudSetupScreen.Region(id: "a", hourNanoUsd: 0, roundTripMicros: 0)) == nil)
        #expect(CloudWords.facts(CloudSetupScreen.Region(id: "a", hourNanoUsd: 120_000_000, roundTripMicros: 23_000))?
            .contains(sidecarText("cloud_region_hour", KitMoney.text(nanoUsd: 120_000_000, form: .price))) == true)
    }

    @Test func aDiskOnlyGrows() {
        #expect(CloudWords.disks(set: 60, least: 60).first == 60)
        #expect(CloudWords.disks(set: 60, least: 60).allSatisfy { 60 <= $0 })
        #expect(CloudWords.disks(set: SdkSidecarCloudDiskMinGib).allSatisfy {
            SdkSidecarCloudDiskMinGib <= $0 && $0 <= SdkSidecarCloudDiskMaxGib
        })
    }

    @Test func aDiskIsWrittenAsTheCloudBillsIt() {
        #expect(CloudWords.disk(100).contains(100.formatted()))
        #expect(CloudWords.disk(1_024).contains(1_024.formatted()))
    }

    @Test func aSizeOfAnotherFormIsAsTheCloudNamesIt() {
        #expect(CloudWords.size("cpu-2") == sidecarText("cloud_size_cpus", 2))
        #expect(CloudWords.size("n2d-standard-2") == "n2d-standard-2")
        #expect(CloudWords.size("cpu-") == "cpu-")
    }

    @Test func aPriceTooLargeToCountDoesNotStopTheApp() {
        #expect(!CloudWords.money(micros: .max).isEmpty)
    }

    @Test func whoVouchesForAnEnclaveIsSaidAndAPlainMachineHasNoLabel() {
        #expect(CloudWords.label(SdkSidecarCloudKindIndexer, cloudId: SdkSidecarCloudGoogle, confidentialId: "tdx")
            == nil)
        #expect(CloudWords.label(SdkSidecarCloudKindAgentsEnclave, cloudId: SdkSidecarCloudGoogle, confidentialId: "tdx")
            == sidecarText("cloud_label_tdx"))
        // where Google didn't say which, nothing is claimed
        #expect(CloudWords.label(SdkSidecarCloudKindAgentsEnclave, cloudId: SdkSidecarCloudGoogle, confidentialId: "")
            == nil)
    }

    @Test func theCloudsOwnWordsAreShownWhereTheAppHasNone() {
        #expect(CloudWords.error("new", text: "Quota exceeded", cloudId: "") == "Quota exceeded")
        #expect(CloudWords.error("new", text: "", cloudId: "") == sidecarText("storage_act_refused"))
    }

    /// The system may close the app once the person leaves it, and nothing else
    /// can finish an enclave.
    @Test func onlyAnEnclaveThatAPhoneMakesNeedsTheAppOpen() {
        var screen = CloudSetupScreen()
        screen.stepId = SdkSidecarCloudSetupMaking
        #expect(CloudWords.notes(screen).isEmpty)
        screen.actId = SdkSidecarCloudSetupActCreate
        screen.choice.kindId = SdkSidecarCloudKindIndexer
        #expect(CloudWords.notes(screen) == [sidecarText("cloud_making_goes_on")])
        screen.choice.kindId = SdkSidecarCloudKindAgentsEnclave
        #if os(iOS)
        #expect(CloudWords.notes(screen) == [
            sidecarText("cloud_making_goes_on"), sidecarText("cloud_making_keep_open"),
        ])
        #else
        #expect(CloudWords.notes(screen) == [sidecarText("cloud_making_goes_on")])
        #endif
    }

    private func enclave(_ id: String = "a", isUnfinished: Bool = true) -> CloudMachine {
        CloudMachine(
            id: id, cloudId: SdkSidecarCloudGoogle, accountName: "", regionId: "us-east1",
            kindId: SdkSidecarCloudKindAgentsEnclave, sizeId: "", diskGib: 0, confidentialId: "",
            stateId: SdkSidecarCloudMachineFailed, reasonText: "", holdsStore: false, monthlyMicros: 0,
            errorId: "", errorText: "", isUnfinished: isUnfinished, tierId: "", isTierOff: false
        )
    }

    @Test func anUnfinishedEnclaveHasItsDeleteOnTheListAndNoPage() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave(), enclave("b", isUnfinished: false)]
        #expect(screen.detailId == nil)
        // known by the list alone, as when its own read failed
        screen.openId = "a"
        #expect(screen.detailId == nil)
        screen.machine = enclave()
        #expect(screen.detailId == nil)
        screen.openId = "b"
        screen.machine = enclave("b", isUnfinished: false)
        #expect(screen.detailId == "b")

        let card = CloudUnfinished(enclave(), in: screen)
        #expect(card.line == sidecarText("cloud_unfinished_line", sidecarText("cloud_google")))
        #expect(card.note == nil)
        #expect(!card.asksSignIn)
        #expect(!card.isBusy)
    }

    /// The sdk says so for as long as the refusal stands, also where the read
    /// after a refused delete succeeds.
    @Test func aDeleteThatWantsASignInAsksForItOnItsOwnCardAlone() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave(), enclave("b")]
        screen.openId = "a"
        screen.machine = enclave()
        screen.notice = CloudNotice(
            id: SdkSidecarCloudMachineNoticeRefused, errorId: SdkSidecarCloudErrorSignIn, text: ""
        )
        #expect(!CloudUnfinished(enclave(), in: screen).asksSignIn)
        screen.needsSignIn = true
        let refused = CloudUnfinished(enclave(), in: screen)
        #expect(refused.asksSignIn)
        #expect(refused.line == sidecarText("cloud_unfinished_signin", sidecarText("cloud_google")))
        #expect(refused.note == nil)
        #expect(!CloudUnfinished(enclave("b"), in: screen).asksSignIn)

        screen.actId = SdkSidecarCloudMachineActSignIn
        #expect(CloudUnfinished(enclave(), in: screen).isBusy)
        #expect(!CloudUnfinished(enclave("b"), in: screen).isBusy)

        // signed in: what is left is deleted by the person's next Delete
        screen.actId = ""
        screen.needsSignIn = false
        screen.notice = CloudNotice(id: SdkSidecarCloudMachineNoticeSignedIn, errorId: "", text: "")
        let signedIn = CloudUnfinished(enclave(), in: screen)
        #expect(!signedIn.asksSignIn)
        #expect(signedIn.note == sidecarText("cloud_notice_signed_in"))
    }

    /// No delete from here can go through any more, so the person may say that
    /// they did it, of that one enclave alone.
    @Test func whereTheCloudLetsThisDeviceInNoMoreThePersonMaySayItIsDeleted() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave(), enclave("b")]
        screen.openId = "a"
        #expect(!CloudUnfinished(enclave(), in: screen).canDeleteRemoved)
        screen.canDeleteRemoved = true
        #expect(CloudUnfinished(enclave(), in: screen).canDeleteRemoved)
        #expect(!CloudUnfinished(enclave("b"), in: screen).canDeleteRemoved)
    }

    /// The sign-in went to another project: the card says so and asks for it
    /// again.
    @Test func aSignInToAnotherProjectIsSaidAndAskedForAgain() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave()]
        screen.openId = "a"
        screen.notice = CloudNotice(
            id: SdkSidecarCloudMachineNoticeRefused, errorId: SdkSidecarCloudErrorOtherAccount, text: ""
        )
        screen.needsSignIn = true
        let card = CloudUnfinished(enclave(), in: screen)
        #expect(card.asksSignIn)
        #expect(card.note == sidecarText("cloud_error_other_account"))
    }

    /// Google ended the sign-in meanwhile: the card says that nothing was lost,
    /// and asks for a new one.
    @Test func aSignInThatGoogleEndedIsSaidAndAskedForAgain() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave()]
        screen.openId = "a"
        screen.notice = CloudNotice(
            id: SdkSidecarCloudMachineNoticeRefused, errorId: SdkSidecarCloudErrorSignInEnded, text: "The core's English."
        )
        screen.needsSignIn = true
        let card = CloudUnfinished(enclave(), in: screen)
        #expect(card.asksSignIn)
        #expect(card.note == sidecarText("cloud_error_sign_in_ended"))
        for (id, key) in [
            (SdkSidecarCloudErrorSignInEnded, "cloud_error_sign_in_ended"),
            (SdkSidecarCloudErrorOtherAccount, "cloud_error_other_account"),
            (SdkSidecarCloudErrorOtherMember, "sidecar_state_other_sign_in"),
            (SdkSidecarCloudErrorReplaced, "sign_in_replaced"),
            (SdkSidecarCloudErrorTierOff, "model_tiers_enclave_off"),
        ] {
            #expect(CloudWords.error(id, text: "The core's English.", cloudId: SdkSidecarCloudGoogle) == sidecarText(key))
        }
    }

    // MARK: a making that failed

    @Test func theWayOnSaysThatGooglesPageComesFirst() {
        var screen = CloudSetupScreen()
        #expect(CloudWords.tryAgain(screen) == String(localized: "Try again"))
        screen.signsInFirst = true
        #expect(CloudWords.tryAgain(screen) == sidecarText("cloud_step_account"))
    }

    @Test func aFailedMakingWaitsForGooglesPageAsTheFirstStepDoes() {
        var screen = CloudSetupScreen()
        screen.stepId = SdkSidecarCloudSetupMaking
        #expect(screen.foot == nil)
        screen.machine = enclave()
        #expect(screen.foot == .failed(canTryAgain: false))
        // one that was denied has Delete alone, whatever comes first
        screen.signsInFirst = true
        #expect(screen.foot == .failed(canTryAgain: false))
        screen.canTryAgain = true
        #expect(screen.foot == .failed(canTryAgain: true))
        screen.actId = SdkSidecarCloudSetupActDelete
        #expect(screen.foot == .failed(canTryAgain: true))
        screen.actId = SdkSidecarCloudSetupActSignIn
        #expect(screen.foot == .waiting)
        // the first step is as it was
        screen.stepId = SdkSidecarCloudSetupAccount
        #expect(screen.foot == .waiting)
        screen.actId = ""
        #expect(screen.foot == .account)
        screen.projects = []
        #expect(screen.foot == nil)
    }

    // MARK: what a machine consists of, and what its delete left

    private func emptied(_ cloudId: String = SdkSidecarCloudGoogle) -> CloudMachinesScreen {
        var screen = CloudMachinesScreen()
        let machine = CloudMachine(
            id: "a", cloudId: cloudId, accountName: "", regionId: "us-east1", kindId: SdkSidecarCloudKindIndexer,
            sizeId: "cpu-2", diskGib: 50, confidentialId: "", stateId: SdkSidecarCloudMachineEmptied, reasonText: "",
            holdsStore: false, monthlyMicros: 25_400_000, errorId: "", errorText: "", isUnfinished: false,
            tierId: "", isTierOff: false
        )
        screen.machines = [machine]
        screen.openId = "a"
        screen.machine = machine
        screen.sizeIds = ["cpu-2"]
        return screen
    }

    @Test func everyPartHasANameAndOnlyOneThatIsThereCostsMoney() {
        let kinds = [
            SdkSidecarCloudPartVm, SdkSidecarCloudPartDisk, SdkSidecarCloudPartBootDisk, SdkSidecarCloudPartAddress,
            SdkSidecarCloudPartNetwork, SdkSidecarCloudPartAccess, SdkSidecarCloudPartStack,
        ]
        #expect(Set(kinds.map { CloudWords.part(.init(kindId: $0)) }).count == kinds.count)
        // one that this build doesn't know goes by its name in the cloud
        #expect(CloudWords.part(.init(kindId: "newer", name: "queue-1")).contains("queue-1"))
        let disk = CloudPart(kindId: SdkSidecarCloudPartDisk, costs: true)
        #expect(CloudWords.costs(disk) == sidecarText("cloud_part_costs"))
        #expect(CloudWords.costs(.init(kindId: SdkSidecarCloudPartDisk, stateId: SdkSidecarCloudPartGone, costs: true)) == nil)
        #expect(CloudWords.costs(.init(kindId: SdkSidecarCloudPartNetwork)) == nil)
    }

    @Test func whatADeleteLeftSaysWhetherItCostsMoney() throws {
        let costs = CloudPart(kindId: SdkSidecarCloudPartDisk, name: "disk-1", stateId: SdkSidecarCloudPartMaybe, costs: true)
        #expect(CloudWords.left(costs) == sidecarText("cloud_left_costs"))
        // the warning stands on its own, and once
        #expect(CloudWords.leftFacts(costs) == sidecarAddress("disk-1"))
        let maybe = CloudPart(kindId: SdkSidecarCloudPartNetwork, stateId: SdkSidecarCloudPartMaybe)
        #expect(CloudWords.leftFacts(maybe) == sidecarText("cloud_left_maybe"))
        let free = CloudPart(kindId: SdkSidecarCloudPartNetwork, name: "net-1")
        #expect(try #require(CloudWords.leftFacts(free)).contains(sidecarText("cloud_left_free")))

        #expect(CloudLeft().isEmpty)
        #expect(!CloudLeft(parts: [free]).isEmpty)
        // the network still names it, whatever became of its parts
        #expect(!CloudLeft(isIndexerLeft: true).isEmpty)
    }

    @Test func anEmptiedMachineHasOneActAndNoPrice() throws {
        var screen = emptied()
        #expect(screen.foot == .finishDelete)
        // its key is gone with the machine: the one press signs in as well
        screen.needsSignIn = true
        #expect(screen.foot == .finishDelete)
        #expect(!screen.offersDelete)
        #expect(!screen.offersSize)
        let machine = try #require(screen.machine)
        let labels = CloudWords.facts(machine).map(\.label)
        #expect(!labels.contains(sidecarText("cloud_cost")))
        #expect(!labels.contains(sidecarText("storage_move_size")))
    }

    @Test func aSignInThatWaitsHasAWayOut() {
        var screen = emptied(SdkSidecarCloudAmazon)
        screen.machine = enclave("a", isUnfinished: false)
        screen.needsSignIn = true
        #expect(screen.foot == .signIn)
        screen.actId = SdkSidecarCloudMachineActSignIn
        #expect(screen.foot == .waiting)
    }

    @Test func theRefusalsOfADeleteAreSaidInTheAppsOwnWords() {
        for (id, words) in [
            (SdkSidecarCloudErrorLeft, sidecarText("cloud_error_left", sidecarText("cloud_aws"))),
            (SdkSidecarSaveNotConfirmed, sidecarText("cloud_error_not_confirmed")),
            (SdkSidecarCloudErrorConsoleLink, sidecarText("cloud_error_console_link")),
            (SdkSidecarCloudErrorNotReleased, sidecarText("cloud_setup_test_version")),
        ] {
            #expect(CloudWords.error(id, text: "The core's English.", cloudId: SdkSidecarCloudAmazon) == words)
        }
    }

    @Test func aTestVersionSaysThatItIsOne() {
        #expect(CloudWords.missing(SdkSidecarCloudMissingTestVersion) == sidecarText("cloud_setup_test_version"))
        #expect(CloudWords.missing(SdkSidecarCloudMissingNone) == sidecarText("cloud_setup_not_here"))
    }

    // MARK: the price, part by part

    @Test func aPartWithoutAPriceHasNoRow() {
        var price = CloudPrice(version: 1, monthlyMicros: 30, confidentialId: "", machineMicros: 20, diskMicros: 10)
        #expect(CloudWords.prices(price).count == 2)
        price.bootDiskMicros = 1
        price.addressMicros = 1
        #expect(CloudWords.prices(price).map(\.label).suffix(2) == [
            sidecarText("cloud_price_boot_disk"), sidecarText("cloud_price_address"),
        ])
        #expect(CloudWords.priceDay(price, cloudId: SdkSidecarCloudGoogle) == nil)
    }

    /// The same day in every time zone, for the calendar has it and no clock.
    @Test func theDayOfThePricesIsTheClouds() throws {
        let day = try #require(CloudPrice.day("2026-12-24"))
        #expect(day == Date(timeIntervalSince1970: 1_798_070_400))
        let price = CloudPrice(version: 1, monthlyMicros: 1, confidentialId: "", pricesDay: day)
        #expect(try #require(CloudWords.priceDay(price, cloudId: SdkSidecarCloudAmazon)).contains("24"))
        #expect(CloudPrice.day("") == nil)
    }

    // MARK: the way back from AWS's console

    @Test func onlyALinkOfTheConsoleIsHandedIn() throws {
        for link in ["ur://cloud/aws#stack=1", "UR://Cloud/aws#stack=1"] {
            #expect(CloudLink.isOne(try #require(URL(string: link))))
        }
        for other in ["ur://bot", "ur://oauth/x-name", "urnetwork://cloud/aws#a", "https://cloud/aws#a"] {
            #expect(!CloudLink.isOne(try #require(URL(string: other))))
        }
    }

    // MARK: one that only a removed device wrote down

    private func unchecked(_ stateId: String = SdkSidecarCloudMachineFailed) -> CloudMachinesScreen {
        var machine = enclave("c", isUnfinished: false)
        machine.unchecked = .init(deviceName: "Old laptop", console: URL(string: "https://console.example.com/c"))
        var screen = CloudMachinesScreen()
        screen.machines = [machine]
        screen.openId = "c"
        screen.machine = machine
        screen.sizeIds = ["small"]
        return screen
    }

    @Test func nothingHereActsOnAMachineThatNobodyChecked() throws {
        var screen = unchecked()
        #expect(screen.detailId == "c")
        // it reads as failed, and doesn't go on in the setup
        #expect(screen.machine?.isInSetup == false)
        #expect(enclave("d", isUnfinished: false).isInSetup)
        for needsSignIn in [false, true] {
            screen.needsSignIn = needsSignIn
            #expect(screen.foot == .unchecked)
            #expect(!screen.offersDelete)
            #expect(!screen.offersSize)
        }
        let machine = try #require(screen.machine)
        let about = try #require(CloudWords.about(machine))
        #expect(about.contains(sidecarText("cloud_unchecked_title")))
        #expect(about.contains("Old laptop"))
    }

    @Test func aMachineThatIsKnownKeepsItsActs() {
        var screen = CloudMachinesScreen()
        screen.openId = "b"
        screen.machine = enclave("b", isUnfinished: false)
        #expect(screen.offersDelete)
        #expect(screen.foot == nil)
        screen.needsSignIn = true
        #expect(screen.foot == .signIn)
        #expect(!screen.offersDelete)
    }

    /// The address is that of a page of the web, or there is none.
    @Test func onlyAPageOfTheWebIsOpened() {
        #expect(CloudMachine.Unchecked.page("https://console.example.com/x") != nil)
        for address in ["", "http://console.example.com", "file:///etc/hosts", "https://", "app-settings:"] {
            #expect(CloudMachine.Unchecked.page(address) == nil)
        }
    }

    @Test func whatLeftTheListMayStillRun() {
        let notice = CloudNotice(id: SdkSidecarCloudMachineNoticeForgotten, errorId: "", text: "")!
        #expect(CloudWords.machineNotice(notice, cloudId: "") == sidecarText("cloud_forget_done"))
        let words = CloudWords.unchecked(.init(isOffItsList: true))
        #expect(words == sidecarText("cloud_unchecked_removed_line", sidecarText("settings_confirm_no_device")))
    }

    @Test func aDeleteThatRunsOrHasNoAnswerIsSaidOnTheCard() {
        var screen = CloudMachinesScreen()
        screen.machines = [enclave()]
        screen.openId = "a"
        screen.machine = enclave()
        screen.needsSignIn = true
        screen.actId = SdkSidecarCloudMachineActDelete
        let running = CloudUnfinished(enclave(), in: screen)
        #expect(running.isBusy)
        #expect(!running.asksSignIn)

        screen.needsSignIn = false
        screen.actId = ""
        screen.notice = CloudNotice(id: SdkSidecarCloudMachineNoticeCheck, errorId: "", text: "")
        #expect(CloudUnfinished(enclave(), in: screen).note == sidecarText("storage_act_check"))
    }

    #if os(iOS)
    @Test func aKeyIsNamedByItsMachineAlone() throws {
        let id = "0b1e0d6e-3b0f-4f3a-9d0c-5b0a7f1c2d3e"
        #expect(try SidecarCloudKeys.tag(of: id) == Data("network.ur.sidecar.cloud.\(id)".utf8))
        for other in [nil, "", "../other", id.uppercased(), id + "0"] {
            #expect(throws: SidecarCloudKeys.Failure.notAMachine) { try SidecarCloudKeys.tag(of: other) }
        }
    }

    /// A Keychain without items, which keeps what it was asked.
    private final class EmptyKeychain: SidecarKeychain {
        var queries: [[String: Any]] = []

        func add(_ attributes: [String: Any]) -> OSStatus { errSecParam }
        func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus { errSecParam }
        func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
            queries.append(query)
            return errSecItemNotFound
        }
        func delete(_ query: [String: Any]) -> OSStatus {
            queries.append(query)
            return errSecItemNotFound
        }
    }

    /// The entitlements' first group, where an item without one goes, is the
    /// tunnel extension's too.
    @Test func aKeyIsInTheAppsOwnGroupOrNowhere() throws {
        let id = "0b1e0d6e-3b0f-4f3a-9d0c-5b0a7f1c2d3e"
        let keychain = EmptyKeychain()
        let keys = SidecarCloudKeys(keychain: keychain, accessGroup: "TEAM.network.ur")
        #expect(try keys.cloudPublicKey(id, create: false).isEmpty)
        #expect(throws: SidecarCloudKeys.Failure.noKey) { try keys.cloudSign(id, digest: Data(count: 32)) }
        try keys.cloudDeleteKey(id)
        #expect(keychain.queries.count == 3)
        #expect(keychain.queries.allSatisfy { $0[kSecAttrAccessGroup as String] as? String == "TEAM.network.ur" })

        let access = try #require(SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil
        ))
        let made = SidecarCloudKeys.attributes(try keys.query(of: id), access: access)
        let kept = try #require(made[kSecPrivateKeyAttrs as String] as? [String: Any])
        #expect(kept[kSecAttrAccessGroup as String] as? String == "TEAM.network.ur")
        #expect(kept[kSecAttrApplicationTag as String] as? Data == (try SidecarCloudKeys.tag(of: id)))

        for group in [nil, ""] {
            let none = SidecarCloudKeys(keychain: keychain, accessGroup: group)
            #expect(throws: SidecarCloudKeys.Failure.noGroup) { try none.cloudPublicKey(id, create: true) }
        }
        #expect(keychain.queries.count == 3)
    }

    @Test func aPublicKeyIsInTheFormThatTheSdkReads() throws {
        let key = P256.Signing.PrivateKey().publicKey
        #expect(SidecarCloudKeys.pkix(point: key.x963Representation) == key.derRepresentation)
    }
    #endif
}
