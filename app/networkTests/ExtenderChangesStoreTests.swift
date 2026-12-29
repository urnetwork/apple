//
//  ExtenderChangesStoreTests.swift
//  networkTests
//
//  The changes of the space's extenders (ExtenderChanges) as the Extenders
//  screen's store makes them: one at a time, also across a screen that closed
//  and the one that opened after it, each to its end, and a failed one said.
//  ExtenderChangesOffMainTests has the threads, ExtenderResetStoreTests the
//  reset.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct ExtenderChangesStoreTests {

    private let deviceManager = DeviceManager(startupMode: .production, automaticallyInitialize: false)

    private final class Count {
        var count = 0
    }

    private let earlierChangesEnded = Count()

    private func openStore(_ controller: ExtenderSettingsController) -> ExtenderSettingsStore {
        let store = ExtenderSettingsStore()
        store.setup(deviceManager, earlierChangeEnded: { earlierChangesEnded.count += 1 })
        store.attach(controller, close: {})
        return store
    }

    @Test func aSaveRunsAloneAndTheNextScreenFindsIt() async throws {
        let controller = ExtenderChangesTestingController()
        let first = openStore(controller)
        first.fields.dnsName = "typed.example"
        let save = Task {
            await first.save()
        }
        try #require(await controller.changeStarted())
        #expect(first.changing == .save)

        // the screen closes, and opens again while the save runs
        first.reset()
        let next = openStore(controller)
        #expect(next.changing == .save)
        #expect(next.fields.dnsName == "")
        next.requestResetExtenders()
        #expect(!next.confirmingResetExtenders)
        #expect(await next.save() == nil)
        #expect(await next.importShare("share", useSettings: false) == nil)
        #expect(await next.resetExtenders() == false)

        controller.release()
        #expect(await save.value == true)
        #expect(controller.madeCalls == ["setSettings", "setPrivateExtender"])
        // the closed form shows nothing, the open one what the save left
        #expect(first.fields == ExtenderSettingsFields())
        #expect(!first.loaded)
        #expect(next.changing == nil)
        #expect(next.fields.dnsName == "typed.example")
        #expect(earlierChangesEnded.count == 1)
    }

    @Test func aRefusedImportSaysWhy() async throws {
        let controller = ExtenderChangesTestingController()
        controller.importError = SdkExtenderImportErrorForeignHost
        controller.release()
        let store = openStore(controller)
        store.fields.dnsName = "typed.example"

        #expect(
            await store.importShare("share", useSettings: false)
                == ExtenderImportOutcome.failed(error: SdkExtenderImportErrorForeignHost)
        )
        #expect(store.changing == nil)
        // nothing was applied, so an unsaved edit stays
        #expect(store.fields.dnsName == "typed.example")
    }

    @Test func withNothingToChangeASaveAndAnImportFail() async throws {
        let store = ExtenderSettingsStore()
        store.setup(deviceManager)

        #expect(await store.save() == false)
        #expect(await store.importShare("share", useSettings: false) == ExtenderImportOutcome.failed(error: ""))
        #expect(store.changing == nil)

        let generic = extenderImportFailure(error: "", networkHost: "network.example")
        let refused = extenderImportFailure(error: SdkExtenderImportErrorInvalid, networkHost: "network.example")
        #expect(String(localized: generic) != String(localized: refused))
    }
}
