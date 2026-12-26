//
//  ExtenderChangesOffMainTests.swift
//  networkTests
//
//  A save and an import of the Extenders screen held in the sdk, which waits
//  in each for the space's extender network to end: the main actor must not
//  run them. The store's other rules for a change are
//  ExtenderChangesStoreTests'.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The sdk controller's side of the store, with no device or space. Each
/// change waits in it until `release`, then leaves its values. On the main
/// thread, where it must not be, it doesn't wait, so that the test can say so.
final class ExtenderChangesTestingController: ExtenderSettingsController, @unchecked Sendable {

    private let started = DispatchSemaphore(value: 0)
    private let released = DispatchSemaphore(value: 0)

    private let stateLock = NSLock()
    private var calls: [String] = []
    private var mainThreadCalls: [String] = []
    private var dnsName = ""
    private var privateIp = ""

    /// what an import answers with
    var importError = ""

    /// the changes asked of the sdk, in order
    var madeCalls: [String] {
        stateLock.withLock { calls }
    }

    var callsOnTheMainThread: [String] {
        stateLock.withLock { mainThreadCalls }
    }

    /// Waits off the main actor for a change to reach the sdk; false after
    /// `timeout`, which fails the test instead of hanging it.
    func changeStarted(timeout: DispatchTimeInterval = .seconds(60)) async -> Bool {
        let started = started
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: started.wait(timeout: .now() + timeout) == .success)
            }
        }
    }

    /// Lets every held change go on, and each later one.
    func release() {
        released.signal()
    }

    private func hold(_ call: String) {
        let onMainThread = Thread.isMainThread
        stateLock.withLock {
            calls.append(call)
            if onMainThread {
                mainThreadCalls.append(call)
            }
        }
        started.signal()
        if !onMainThread {
            released.wait()
            released.signal()
        }
    }

    func getSettings() -> SdkExtenderSettings? {
        let settings = SdkExtenderSettings()
        settings.dnsName = stateLock.withLock { dnsName }
        settings.dnsNameDefault = settings.dnsName.isEmpty
        settings.gossipUrlDefault = true
        settings.hosts = SdkNewStringList()
        settings.networkHost = "network.example"
        return settings
    }

    func setSettings(_ dnsName: String?, gossipUrl: String?, hosts: SdkStringList?) -> SdkExtenderSettings? {
        hold("setSettings")
        stateLock.withLock { self.dnsName = dnsName ?? "" }
        return getSettings()
    }

    func getPrivateExtender() -> SdkNetExtender? {
        let netExtender = SdkNetExtender()
        netExtender.ip = stateLock.withLock { privateIp }
        return netExtender
    }

    func setPrivateExtender(_ ip: String?, secret: String?) -> Bool {
        hold("setPrivateExtender")
        stateLock.withLock { privateIp = ip ?? "" }
        return true
    }

    func resetExtenders() -> SdkExtenderSettings? {
        hold("resetExtenders")
        stateLock.withLock {
            dnsName = ""
            privateIp = ""
        }
        return getSettings()
    }

    func importShare(_ text: String?, useSettings: Bool) -> SdkExtenderImportResult? {
        hold("importShare")
        let result = SdkExtenderImportResult()
        result.ok = importError.isEmpty
        result.error = importError
        if result.ok {
            stateLock.withLock { dnsName = "imported.example" }
            result.importedCount = 3
        }
        return result
    }

    // not what these tests drive

    func buildShare(_ includeSettings: Bool) -> SdkExtenderShareResult? {
        nil
    }

    func decodeShare(_ text: String?) -> SdkExtenderShareDecodeResult? {
        nil
    }
}

@MainActor
struct ExtenderChangesOffMainTests {

    private func openStore(_ controller: ExtenderSettingsController) -> ExtenderSettingsStore {
        let store = ExtenderSettingsStore()
        store.setup(DeviceManager(startupMode: .production, automaticallyInitialize: false))
        store.attach(controller, close: {})
        return store
    }

    // the main actor goes on here while the save is still held
    @Test func aSaveHeldInTheSdkLeavesTheMainActorFree() async throws {
        let controller = ExtenderChangesTestingController()
        let store = openStore(controller)
        store.fields.dnsName = "typed.example"
        store.privateExtender.ip = "192.0.2.7"

        let save = Task {
            _ = await store.save()
        }
        try #require(await controller.changeStarted())
        #expect(controller.callsOnTheMainThread == [])
        controller.release()
        await save.value

        #expect(controller.madeCalls == ["setSettings", "setPrivateExtender"])
        #expect(controller.callsOnTheMainThread == [])
        #expect(store.fields.dnsName == "typed.example")
        #expect(store.privateExtender.ip == "192.0.2.7")
    }

    @Test func anImportHeldInTheSdkLeavesTheMainActorFree() async throws {
        let controller = ExtenderChangesTestingController()
        let store = openStore(controller)

        let importing = Task {
            await store.importShare("share", useSettings: true) == ExtenderImportOutcome.imported(count: 3)
        }
        try #require(await controller.changeStarted())
        #expect(controller.callsOnTheMainThread == [])
        controller.release()

        #expect(await importing.value)
        #expect(controller.madeCalls == ["importShare"])
        #expect(store.fields.dnsName == "imported.example")
    }
}
