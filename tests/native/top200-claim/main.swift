// The one-tap Top 200 claim and Convert to TAO around the sdk: the spot key's
// store, the app-wide claim, its one notification, the conversion's amount field
// and the words of both. The production sources run against a synthetic sdk, an
// in-memory keychain and an in-memory notification center. One scenario per
// process, named by the argument. Generated values only: no real key.

import Combine
import Foundation
import Security
import URnetworkSdk
import UserNotifications

/// The date's own format is the app's (SnPayoutLine.formatTime); here a date
/// shows which moment a text was given.
enum SnPayoutLine {
    static func formatTime(_ millis: Int64) -> String {
        "@\(millis)"
    }
}

var checks = 0
var failures: [String] = []

func check(_ passed: Bool, _ what: String) {
    checks += 1
    if !passed {
        failures.append(what)
    }
}

/// Generic passwords in memory: an add never replaces, and `failure` answers
/// every call, as a locked device or a missing entitlement does.
final class FakeKeychain: BittensorKeychain {
    private(set) var items: [[String: Any]] = []
    private(set) var adds: [[String: Any]] = []
    private(set) var queries: [[String: Any]] = []
    var failure: OSStatus?
    /// what a read finds in place of the data that was added
    var readsBack: Data?

    private func matches(_ item: [String: Any], _ query: [String: Any]) -> Bool {
        [kSecAttrService, kSecAttrAccount, kSecAttrAccessGroup].allSatisfy { key in
            item[key as String] as? String == query[key as String] as? String
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        adds.append(attributes)
        if let failure {
            return failure
        }
        if items.contains(where: { matches($0, attributes) }) {
            return errSecDuplicateItem
        }
        items.append(attributes)
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
        queries.append(query)
        if let failure {
            return failure
        }
        guard let item = items.first(where: { matches($0, query) }) else {
            return errSecItemNotFound
        }
        let data = readsBack ?? (item[kSecValueData as String] as? Data) ?? Data()
        result = data as CFData
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        queries.append(query)
        if let failure {
            return failure
        }
        let count = items.count
        items.removeAll { matches($0, query) }
        return items.count < count ? errSecSuccess : errSecItemNotFound
    }
}

let accessGroup = "EXAMPLE.example.bittensor-key"
let networkA = "synthetic-network-a"
let networkB = "synthetic-network-b"

func generatedSeed() -> String {
    (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
}

func makePayoutStore(_ keychain: FakeKeychain) -> BittensorLocalKeyStore {
    BittensorLocalKeyStore(
        keychain: keychain,
        accessGroup: accessGroup,
        notes: UserDefaults(suiteName: "example.top200-claim-test")!
    )
}

func makeSpotStore(_ keychain: FakeKeychain, group: String? = accessGroup) -> SnFleetSpotKeyStore {
    SnFleetSpotKeyStore(keychain: keychain, accessGroup: group, payoutKey: makePayoutStore(keychain))
}

/// What the main queue holds so far has run, and what that queued.
@MainActor
func settled() async {
    for _ in 0..<4 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}

// MARK: the spot key's store

/// Written, read back, one per network, never replaced, and gone with the
/// account alone.
@MainActor
func storeScenario() {
    let keychain = FakeKeychain()
    let store = makeSpotStore(keychain)
    let seed = generatedSeed()

    check(store.loadSnFleetHotkeySeed(networkA) == "", "a network with no spot key must read as none")
    check(store.saveSnFleetHotkeySeed(networkA, seedHex: seed), "the seed was not saved")
    check(store.loadSnFleetHotkeySeed(networkA) == seed, "the seed did not read back")
    check(store.loadSnFleetHotkeySeed(networkB) == "", "another network reads this one's seed")

    let added = keychain.adds[0]
    check(added[kSecClass as String] as? String == kSecClassGenericPassword as String, "not a generic password")
    check(added[kSecAttrService as String] as? String == "network.ur.sn-fleet-hotkey", "not the spot key's service")
    check(added[kSecAttrAccount as String] as? String == networkA, "the account is not the network id")
    check(added[kSecAttrAccessGroup as String] as? String == accessGroup, "not in the payout key's group")
    check(added[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String, "the item can leave this device")
    check(added[kSecAttrSynchronizable as String] as? Bool == false, "the item is synced")
    check(added[kSecUseDataProtectionKeychain as String] as? Bool == true, "not in the data protection keychain")

    // the first key holds the spot
    check(!store.saveSnFleetHotkeySeed(networkA, seedHex: generatedSeed()), "a second seed was taken")
    check(store.loadSnFleetHotkeySeed(networkA) == seed, "a second seed replaced the first")
    check(!store.saveSnFleetHotkeySeed(networkB, seedHex: ""), "an empty seed was taken")

    // the payout key is its own item, handed on as its store answers
    check(store.loadSnFleetColdkeyPhrase(networkA) == "", "a network with no payout key must read as none")
    check(makePayoutStore(keychain).addKey(networkA, mnemonic: "synthetic phrase", address: "synthetic-address"), "the payout key was not saved")
    check(store.loadSnFleetColdkeyPhrase(networkA) == "synthetic phrase", "the payout key's phrase was changed")
    check(makePayoutStore(keychain).deleteKey(networkA), "the payout key was not deleted")
    check(store.loadSnFleetHotkeySeed(networkA) == seed, "the spot key went with the recovery phrase")

    // the account's deletion takes this network's alone
    check(store.saveSnFleetHotkeySeed(networkB, seedHex: seed), "a second network has no key of its own")
    check(store.forgetNetwork(networkId: networkA), "the account's deletion left the seed")
    check(store.loadSnFleetHotkeySeed(networkA) == "", "the seed outlived the account")
    check(store.loadSnFleetHotkeySeed(networkB) == seed, "another network's seed went too")
    check(store.forgetNetwork(networkId: networkA), "nothing to delete is not a failure")
    check(keychain.queries.allSatisfy { $0[kSecAttrAccessGroup as String] as? String == accessGroup }, "a call looked outside the payout key's group")
}

/// "" says there is certainly no key, and the sdk then makes one: nothing that
/// failed may say it.
@MainActor
func unreadableScenario() {
    let unavailable = SdkBittensorLocalKeyStoreUnavailable
    let keychain = FakeKeychain()
    let store = makeSpotStore(keychain)
    let seed = generatedSeed()
    check(store.saveSnFleetHotkeySeed(networkA, seedHex: seed), "the seed was not saved")

    for status in [errSecInteractionNotAllowed, errSecMissingEntitlement, errSecNotAvailable, errSecAuthFailed, errSecDecode, errSecUserCanceled] {
        keychain.failure = status
        check(store.loadSnFleetHotkeySeed(networkA) == unavailable, "status \(status) read as an answer")
        check(!store.saveSnFleetHotkeySeed(networkB, seedHex: seed), "status \(status) counted as saved")
        check(!store.forgetNetwork(networkId: networkA), "status \(status) counted as deleted")
    }
    keychain.failure = nil
    check(store.loadSnFleetHotkeySeed(networkA) == seed, "the seed is gone after the failures")

    // an item that holds nothing readable is a key that can't be read
    for data in [Data(), Data([0xff, 0xfe])] {
        keychain.readsBack = data
        check(store.loadSnFleetHotkeySeed(networkA) == unavailable, "an unreadable item read as an answer")
    }
    // an add the keychain took but does not give back is not saved
    keychain.readsBack = Data(generatedSeed().utf8)
    check(!store.saveSnFleetHotkeySeed(networkB, seedHex: seed), "a seed that reads back as another counted as saved")
    keychain.readsBack = nil

    // with no group of the app's own the item would land in the group the
    // tunnel extension shares: nothing is read or written
    for group in [nil, ""] as [String?] {
        let calls = keychain.adds.count + keychain.queries.count
        let groupless = makeSpotStore(keychain, group: group)
        check(groupless.loadSnFleetHotkeySeed(networkA) == unavailable, "no group read as an answer")
        check(!groupless.saveSnFleetHotkeySeed(networkA, seedHex: seed), "a seed was saved with no group")
        check(keychain.adds.count + keychain.queries.count == calls, "the keychain was called with no group")
    }
    for networkId in [nil, ""] as [String?] {
        check(store.loadSnFleetHotkeySeed(networkId) == unavailable, "no network read as an answer")
        check(!store.saveSnFleetHotkeySeed(networkId, seedHex: seed), "a seed was saved for no network")
    }
}

// MARK: the notification

/// The notification center, with its answers held until a scenario gives them.
final class FakeCenter: Top200ClaimNoticeCenter {
    private(set) var asks: [@Sendable (Bool) -> Void] = []
    /// the posts, by seconds from now, and the removals, in order
    var log: [String] = []
    private(set) var requests: [UNNotificationRequest] = []
    var addSucceeds = true

    func allowed(_ answer: @escaping @Sendable (Bool) -> Void) {
        asks.append(answer)
    }

    func add(_ request: UNNotificationRequest, _ added: @escaping @Sendable (Bool) -> Void) {
        requests.append(request)
        let seconds = (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval ?? -1
        log.append("add \(Int(seconds))")
        added(addSucceeds)
    }

    func removePending(_ identifier: String) {
        log.append("remove")
    }

    func removeDelivered(_ identifier: String) {
        log.append("remove delivered")
    }
}

@MainActor
func noticeScenario() async {
    let center = FakeCenter()
    var now: Int64 = 1_000_000
    let notice = Top200ClaimNotice(center: center, nowMillis: { now })

    // nothing known: what is posted stays, and nobody is asked
    notice.follow(known: false, atMillis: 0)
    notice.follow(known: false, atMillis: 5_000_000)
    check(center.log.isEmpty && center.asks.isEmpty, "an unknown reminder changed the notification")

    // no reminder: taken back, once, and nobody is asked
    notice.follow(known: true, atMillis: 0)
    notice.follow(known: true, atMillis: 0)
    check(center.log == ["remove", "remove delivered"] && center.asks.isEmpty, "no reminder: \(center.log)")

    // the first moment asks, and posts once however many snapshots say it
    center.log = []
    notice.follow(known: true, atMillis: 1_060_000)
    notice.follow(known: true, atMillis: 1_060_000)
    check(center.asks.count == 1 && center.log.isEmpty, "the permission was asked for \(center.asks.count) times")
    center.asks[0](true)
    await settled()
    notice.follow(known: true, atMillis: 1_060_000)
    await settled()
    check(center.log == ["remove delivered", "add 60"], "one moment posted: \(center.log)")
    check(center.requests.first?.identifier == "network.ur.top200-claim", "not the claim's one identifier")
    check(center.requests.first?.content.title == "Continue your Top 200 claim", "not the notification's title")
    check(center.requests.first?.content.body == "Open URnetwork on this device for the next step.", "not the notification's text")

    // the same moment once it has passed: the system showed it
    now = 1_100_000
    notice.follow(known: true, atMillis: 1_060_000)
    await settled()
    check(center.log == ["remove delivered", "add 60"], "a moment that passed was posted again: \(center.log)")

    // moved, and taken back before the answer comes: nothing is posted
    center.log = []
    notice.follow(known: true, atMillis: 1_200_000)
    notice.takeBack()
    center.asks[1](true)
    await settled()
    check(center.log == ["remove", "remove delivered"], "a notification came back after it was taken back: \(center.log)")

    // moved twice: the late answer to the earlier moment posts nothing
    center.log = []
    notice.follow(known: true, atMillis: 1_200_000)
    notice.follow(known: true, atMillis: 1_300_000)
    center.asks[3](true)
    center.asks[2](true)
    await settled()
    check(center.log == ["remove delivered", "add 200"], "the earlier moment was posted: \(center.log)")

    // refused, or not posted: the next snapshot tries again
    center.log = []
    notice.follow(known: true, atMillis: 1_400_000)
    center.asks[4](false)
    await settled()
    check(center.log.isEmpty, "posted without permission")
    center.addSucceeds = false
    notice.follow(known: true, atMillis: 1_400_000)
    center.asks[5](true)
    await settled()
    center.addSucceeds = true
    notice.follow(known: true, atMillis: 1_400_000)
    center.asks[6](true)
    await settled()
    check(center.log.filter { $0 == "add 300" }.count == 2, "a post that failed was not tried again: \(center.log)")

    // a launch whose first answer names a moment that passed
    let relaunched = FakeCenter()
    let next = Top200ClaimNotice(center: relaunched, nowMillis: { now })
    next.follow(known: true, atMillis: 1_060_000)
    await settled()
    check(relaunched.log == ["remove"] && relaunched.asks.isEmpty, "a moment that passed was shown again: \(relaunched.log)")
}

// MARK: the app's one claim

@MainActor
func claimScenario() async {
    let center = FakeCenter()
    let store = Top200ClaimStore(
        notice: Top200ClaimNotice(center: center, nowMillis: { 1_000_000 }),
        makeClaim: { device in
            (device as? SdkDeviceRemote).flatMap { SdkTop200Claim(device: $0, store: makeSpotStore(FakeKeychain())) }
        }
    )
    let devices = CurrentValueSubject<SdkDeviceRemote?, Never>(nil)
    store.follow(devices)
    check(SdkSnFleetClaimViewController.made.isEmpty, "a claim was opened with nobody signed in")
    // a launch before the sign-in is read says nothing about a reminder
    check(center.log.isEmpty, "the notification changed with nobody signed in: \(center.log)")

    let first = SdkDeviceRemote()
    devices.send(first)
    devices.send(first)
    check(SdkSnFleetClaimViewController.made.count == 1, "one device has \(SdkSnFleetClaimViewController.made.count) claims")
    let controller = SdkSnFleetClaimViewController.made[0]
    check(!store.info.loaded, "the claim starts loaded")

    // the newest snapshot, on the main actor, whatever thread it came on
    controller.snapshot.loaded = true
    controller.snapshot.screen = "ready"
    controller.snapshot.tileTaps = true
    controller.snapshot.remindKnown = true
    controller.snapshot.remindAtMillis = 1_030_000
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().async {
            controller.publish()
            continuation.resume()
        }
    }
    await settled()
    check(store.info.loaded && store.info.screen == "ready" && store.info.tileTaps, "the snapshot did not arrive")
    check(center.asks.count == 1, "the snapshot's reminder was not taken")

    // seen only while a view shows it and the app is in front
    let tile = UUID()
    let screen = UUID()
    store.setVisible(true, view: tile)
    check(controller.calls.isEmpty, "seen with the app away: \(controller.calls)")
    store.setPresentationActive(true)
    check(controller.calls == ["visible(true)", "checkNow"], "in front: \(controller.calls)")
    store.setVisible(true, view: screen)
    store.setVisible(false, view: tile)
    check(controller.calls.count == 2, "the screen took the tile's place unseen: \(controller.calls)")
    store.setVisible(false, view: screen)
    store.setVisible(true, view: screen)
    store.setPresentationActive(false)
    check(Array(controller.calls.dropFirst(2)) == ["visible(false)", "visible(true)", "visible(false)"], "away: \(controller.calls)")

    // each action once
    store.tap()
    store.submitWalletSignature("synthetic-signature")
    store.leave()
    store.rejoin()
    check(Array(controller.calls.dropFirst(5)) == ["tap", "signature(synthetic-signature)", "leave", "rejoin"], "the actions: \(controller.calls)")

    // the sign-out ends it, and takes the notification back
    store.signedOut()
    check(Array(controller.calls.suffix(2)) == ["unlisten", "close"], "the sign-out left the claim open: \(controller.calls)")
    check(store.info == Top200ClaimInfo(), "the account's claim still shows")
    check(center.log == ["remove", "remove delivered"], "the sign-out left the notification: \(center.log)")
    devices.send(nil)
    store.tap()
    check(controller.calls.last == "close", "a closed claim was called: \(controller.calls)")
    check(controller.calls.filter { $0 == "close" }.count == 1, "the claim closed twice")

    // the next sign-in has its own, told what shows now
    store.setPresentationActive(true)
    devices.send(SdkDeviceRemote())
    check(SdkSnFleetClaimViewController.made.count == 2, "the next sign-in has no claim")
    check(SdkSnFleetClaimViewController.made.last?.calls == ["visible(true)"], "the next claim was not told what shows")
    controller.publish()
    await settled()
    check(!store.info.loaded, "a closed claim's snapshot shows")
}

// MARK: the conversion

@MainActor
func convertScenario() async {
    let key = makePayoutStore(FakeKeychain())
    let model = BittensorConvertModel(convert: SdkBittensorConvert(device: SdkDeviceRemote(), store: key))
    let controller = SdkBittensorConvertViewController.made[0]

    controller.snapshot.screen = SdkBittensorConvertScreenForm
    controller.publish()
    await settled()
    check(model.info.screen == SdkBittensorConvertScreenForm, "the snapshot did not arrive")

    // the user's text stays what they typed, whatever the snapshots echo
    model.edit("1")
    model.edit("1,")
    model.edit("1,")
    check(controller.calls == ["amount(1)", "amount(1,)"], "the edits: \(controller.calls)")
    controller.snapshot.amountText = "1"
    controller.snapshot.receiveText = "0.004 TAO"
    controller.publish()
    await settled()
    check(model.amount == "1," && model.info.receiveText == "0.004 TAO", "a snapshot replaced what the user typed: \(model.amount)")

    // Max sets the field, once
    model.useMax()
    controller.snapshot.amountText = "12.5"
    controller.snapshot.amountGeneration = 1
    controller.publish()
    await settled()
    check(model.amount == "12.5", "Max did not set the field: \(model.amount)")
    model.edit("12")
    controller.publish()
    await settled()
    check(model.amount == "12", "Max set the field again: \(model.amount)")

    // one confirm sends once, and start over clears the field
    model.confirm()
    model.checkNow()
    model.startOver()
    check(Array(controller.calls.suffix(4)) == ["amount(12)", "confirm", "checkNow", "startOver"], "the actions: \(controller.calls)")
    controller.snapshot.amountText = ""
    controller.snapshot.amountGeneration = 2
    controller.publish()
    await settled()
    check(model.amount.isEmpty, "the fresh form holds \(model.amount)")

    // closed with its screen, once
    model.close()
    model.close()
    check(Array(controller.calls.suffix(2)) == ["unlisten", "close"], "the screen's close: \(controller.calls)")
    check(controller.calls.filter { $0 == "close" }.count == 1, "the controller closed twice")
}

// MARK: the words

/// Prints the words of each "claim:<id>" or "convert:<id>", for the root test
/// to hold against its table.
func textScenario(_ ids: [String]) {
    let claim = Top200ClaimInfo(
        dateMillis: 111,
        amountText: "AMOUNT",
        soldText: "SOLD",
        receivedText: "RECEIVED",
        chosen: 40,
        ready: 30,
        bound: 20,
        stillToUpdate: 10,
        deviceDateMillis: 222
    )
    let convert = BittensorConvertInfo(
        feeText: "FEE",
        remainderText: "REMAINDER",
        errorText: "LIMIT",
        soldText: "SOLD",
        receivedText: "RECEIVED"
    )
    for id in ids {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        let text = parts[0] == "claim"
            ? Top200ClaimText.text(parts[1], claim: claim)
            : BittensorConvertText.text(parts[1], convert: convert)
        print("\(id)\t\(text ?? "<nil>")")
    }
    check(Top200ClaimText.text("") == nil && BittensorConvertText.text("") == nil, "an empty id has words")
    check(Top200ClaimText.text("synthetic_unknown") == nil && BittensorConvertText.text("synthetic_unknown") == nil, "an unknown id has words")
}

let scenario = CommandLine.arguments.dropFirst().first ?? ""
Task { @MainActor in
    switch scenario {
    case "store":
        storeScenario()
    case "unreadable":
        unreadableScenario()
    case "notice":
        await noticeScenario()
    case "claim":
        await claimScenario()
    case "convert":
        await convertScenario()
    case "text":
        textScenario(Array(CommandLine.arguments.dropFirst(2)))
    default:
        FileHandle.standardError.write("unknown scenario \(scenario)\n".data(using: .utf8)!)
        exit(2)
    }
    if failures.isEmpty {
        print("top200 claim, \(scenario): \(checks) checks passed")
        exit(0)
    }
    for failure in failures {
        print("top200 claim, \(scenario): \(failure)")
    }
    exit(1)
}
// the main run loop serves the main queue on the main thread
RunLoop.main.run()
