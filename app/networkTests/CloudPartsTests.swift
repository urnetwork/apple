//
//  CloudPartsTests.swift
//  networkTests
//
//  What a machine is made of at the person's own cloud and what a delete left
//  there: the words, and that nothing that costs money is said as if it didn't.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct CloudPartsTests {
    private static let kinds = [
        SdkSidecarCloudPartVm, SdkSidecarCloudPartDisk, SdkSidecarCloudPartBootDisk, SdkSidecarCloudPartAddress,
        SdkSidecarCloudPartNetwork, SdkSidecarCloudPartAccess, SdkSidecarCloudPartStack,
    ]

    private func part(
        _ kindId: String = SdkSidecarCloudPartDisk, name: String = "disk-1", stateId: String = SdkSidecarCloudPartThere,
        costs: Bool = true
    ) -> CloudPart {
        CloudPart(kindId: kindId, name: name, stateId: stateId, costs: costs)
    }

    private func machine(_ stateId: String) -> CloudMachine {
        CloudMachine(
            id: "a", cloudId: SdkSidecarCloudGoogle, accountName: "project", regionId: "europe-west1",
            kindId: SdkSidecarCloudKindIndexer, sizeId: "cpu-2", diskGib: 100, confidentialId: "", stateId: stateId,
            reasonText: "", holdsStore: false, monthlyMicros: 0, errorId: "", errorText: "", isUnfinished: false,
            tierId: "", isTierOff: false
        )
    }

    @Test func eachPartHasAName() {
        let titles = Self.kinds.map { CloudPartWords.title(part($0)) }
        #expect(Set(titles).count == Self.kinds.count)
        #expect(CloudPartWords.title(part("newer", name: "queue-1")).contains("queue-1"))
    }

    @Test func aPartThatIsGoneCostsNothing() {
        #expect(CloudPartWords.costs(part()) != nil)
        #expect(CloudPartWords.costs(part(stateId: SdkSidecarCloudPartGone)) == nil)
        #expect(CloudPartWords.costs(part(costs: false)) == nil)
    }

    @Test func whatIsLeftSaysWhetherItCosts() {
        let costs = CloudPartWords.left(part(stateId: SdkSidecarCloudPartMaybe))
        let maybe = CloudPartWords.left(part(stateId: SdkSidecarCloudPartMaybe, costs: false))
        let free = CloudPartWords.left(part(costs: false))
        #expect(Set([costs, maybe, free]).count == 3)
        #expect(costs == sidecarText("cloud_left_costs"))
    }

    @Test func whatNobodyChargesForAnyMoreHasOneButtonAndNoPrice() {
        var screen = CloudMachinesScreen()
        screen.machine = machine(SdkSidecarCloudMachineEmptied)
        screen.canFinishDelete = true
        screen.sizeIds = ["cpu-2"]
        #expect(screen.foot == .finishDelete)
        #expect(!screen.offersDelete && !screen.offersSize)
        #expect(!CloudWords.facts(machine(SdkSidecarCloudMachineEmptied)).contains { $0.label == sidecarText("cloud_cost") })
    }

    @Test func theWaitForTheConsoleHasAWayOut() {
        var screen = CloudMachinesScreen()
        screen.needsSignIn = true
        #expect(screen.foot == .signIn)
        screen.actId = SdkSidecarCloudMachineActSignIn
        screen.canPasteLink = true
        #expect(screen.foot == .waiting)
    }

    @Test func thePriceSaysWhatItIsMadeOf() {
        let price = CloudPrice(
            version: 1, monthlyMicros: 30_000_000, confidentialId: "", machineMicros: 20_000_000,
            diskMicros: 6_000_000, bootDiskMicros: 1_000_000, addressMicros: 0, pricesDate: "2026-12-24"
        )
        #expect(CloudWords.parts(of: price).map(\.label) == [
            sidecarText("cloud_part_vm"), sidecarText("cloud_disk"), sidecarText("cloud_price_boot_disk"),
        ])
        #expect(CloudWords.pricesDate(price, cloudId: SdkSidecarCloudGoogle)?.contains("24") == true)
        #expect(CloudWords.pricesDate(
            CloudPrice(version: 1, monthlyMicros: 1, confidentialId: ""), cloudId: SdkSidecarCloudGoogle
        ) == nil)
    }

    @Test func theTwoNewRefusalsHaveTheAppsOwnWords() {
        for id in [SdkSidecarCloudErrorLeft, SdkSidecarSaveNotConfirmed] {
            #expect(!CloudWords.error(id, text: "internal words", cloudId: SdkSidecarCloudAmazon).contains("internal"))
        }
        #expect(CloudWords.error(SdkSidecarCloudErrorLeft, text: "", cloudId: SdkSidecarCloudAmazon)
            .contains(CloudWords.name(SdkSidecarCloudAmazon)))
    }

    @Test func onlyTheConsolesLinksGoToTheWaitingSignIn() throws {
        #expect(CloudLink.isOne(try #require(URL(string: "ur://cloud/aws#x=1"))))
        for other in ["ur://oauth/x-name", "urnetwork://cloud/aws", "https://ur.io/cloud"] {
            #expect(!CloudLink.isOne(try #require(URL(string: other))))
        }
    }
}
