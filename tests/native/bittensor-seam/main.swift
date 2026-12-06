// The payout key's seam and store (BittensorKeyFlowSeam.swift,
// BittensorLocalKeyStore.swift) against a synthetic sdk flow and an in-memory
// keychain behind the store's own seam (BittensorKeychain): the flow is made
// and changed off the main thread while securityd holds the keychain, the
// calls run in the order the app made them, and the reads answer at once
// without the keychain. One scenario per process, named by the argument.
// Synthetic values only.

import Foundation
import URnetworkSdk

var checks = 0
var failures: [String] = []

func check(_ passed: Bool, _ what: String) {
    checks += 1
    if !passed {
        failures.append(what)
    }
}

/// The keychain the store calls, in memory: each call records whether it ran
/// on the main thread, and can be held at a gate as a busy securityd holds
/// it, until a later turn of the main queue opens it.
final class FakeBittensorKeychain: BittensorKeychain, @unchecked Sendable {
    private let stateLock = NSCondition()
    private var items: [[String: Any]] = []
    private var gateClosed = false
    private var whenHeld: (() -> Void)?
    private(set) var calls = 0
    private(set) var mainThreadCalls = 0
    private(set) var heldCalls = 0
    private(set) var gateTimeouts = 0
    // only a call held on the main thread, which the main thread then never
    // opens, waits it out, and is recorded instead of hanging the test
    private let gateBound: TimeInterval = 10

    func closeGate(whenHeld: @escaping () -> Void) {
        stateLock.lock()
        defer { stateLock.unlock() }
        gateClosed = true
        self.whenHeld = whenHeld
    }

    func openGate() {
        stateLock.lock()
        defer { stateLock.unlock() }
        gateClosed = false
        stateLock.broadcast()
    }

    var counts: (calls: Int, mainThreadCalls: Int, heldCalls: Int, gateTimeouts: Int) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (calls, mainThreadCalls, heldCalls, gateTimeouts)
    }

    /// An item as the store adds one, put here without a call.
    func seed(_ attributes: [String: Any]) {
        stateLock.lock()
        defer { stateLock.unlock() }
        items.append(attributes)
    }

    private func enter() {
        let held = { () -> (() -> Void)?? in
            stateLock.lock()
            defer { stateLock.unlock() }
            calls += 1
            if Thread.isMainThread {
                mainThreadCalls += 1
            }
            guard gateClosed else {
                return nil
            }
            heldCalls += 1
            let first = whenHeld
            whenHeld = nil
            return .some(first)
        }()
        guard let held else {
            return
        }
        held?()
        stateLock.lock()
        defer { stateLock.unlock() }
        let deadline = Date().addingTimeInterval(gateBound)
        while gateClosed {
            if !stateLock.wait(until: deadline) {
                gateTimeouts += 1
                gateClosed = false
                stateLock.broadcast()
                return
            }
        }
    }

    private func matches(_ item: [String: Any], _ query: [String: Any]) -> Bool {
        for key in [kSecAttrService as String, kSecAttrAccount as String, kSecAttrAccessGroup as String] {
            guard let wanted = query[key] else {
                continue
            }
            guard let held = item[key], "\(held)" == "\(wanted)" else {
                return false
            }
        }
        return true
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        if items.contains(where: { matches($0, attributes) }) {
            return errSecDuplicateItem
        }
        items.append(attributes)
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        guard let item = items.first(where: { matches($0, query) }) else {
            return errSecItemNotFound
        }
        if query[kSecReturnAttributes as String] as? Bool == true {
            result = item as CFDictionary
        } else {
            result = (item[kSecValueData as String] as? Data ?? Data()) as CFData
        }
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        enter()
        stateLock.lock()
        defer { stateLock.unlock() }
        let count = items.count
        items.removeAll { matches($0, query) }
        return items.count < count ? errSecSuccess : errSecItemNotFound
    }
}

let networkId = "synthetic-network"
let accessGroup = "EXAMPLE.example.bittensor-key"
let phrase = "synthetic one two three four five six seven eight nine ten eleven"
let address = "synthetic-address"

let keychain = FakeBittensorKeychain()
let notes = UserDefaults(suiteName: "example.bittensor-seam-test")!
let store = BittensorLocalKeyStore(keychain: keychain, accessGroup: accessGroup, notes: notes)
keychain.seed([
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: BittensorLocalKeyStore.keychainService,
    kSecAttrAccount as String: networkId,
    kSecAttrAccessGroup as String: accessGroup,
    kSecAttrGeneric as String: Data(address.utf8),
    kSecValueData as String: Data(phrase.utf8),
])

/// Once the calls queued on the store's queue so far ran, and what they
/// published landed on the main actor.
@MainActor
func settled() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        BittensorLocalKeyStore.queue.async {
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}

/// The flow is made and changed off the main thread while securityd holds
/// the keychain: the main actor goes on, the card loads, and the calls land.
@MainActor
func mainActorScenario() async {
    // securityd answers in a later turn of the main queue once it holds a
    // call: a call held on the main thread holds that turn back, until the
    // gate's bound, which the keychain records
    keychain.closeGate {
        DispatchQueue.main.async {
            keychain.openGate()
        }
    }
    let changes = NSLock()
    var changed = 0
    let seam = SdkBittensorKeyFlow(api: nil, networkId: networkId, store: store)
    seam.onChange {
        changes.lock()
        changed += 1
        changes.unlock()
    }
    // the card the model starts from: the flow is still being made
    check(seam.card.state == SdkBittensorLocalKeyStateLoading,
          "the flow was made on the main actor, its read of the store with it")
    seam.reload()
    seam.openScreen()
    seam.reveal(authenticated: true)
    seam.confirmKeep()
    seam.confirmDelete()
    check(!seam.screen.open, "a call that reads the store ran on the main actor")

    await settled()
    let counts = keychain.counts
    check(0 < counts.heldCalls, "securityd held no call: the scenario did not run")
    check(counts.gateTimeouts == 0, "a keychain call waited on the main thread for securityd (\(counts.gateTimeouts) held to the bound)")
    check(counts.mainThreadCalls == 0, "\(counts.mainThreadCalls) keychain calls ran on the main thread")
    check(seam.card.storedAddress == address, "the made flow does not have the stored key")
    check(seam.screen.open && seam.screen.confirming == SdkBittensorLocalKeyConfirmDelete,
          "the calls did not land in the order made")
    let published = changes.withLock { changed }
    check(6 <= published, "the model heard \(published) changes, want the made flow's and each call's")
}

/// The calls run in the order the app made them, a hide is never overtaken by
/// a reveal made before it, and the reads answer at once without the keychain.
@MainActor
func orderScenario() async {
    let seam = SdkBittensorKeyFlow(api: nil, networkId: networkId, store: store)
    seam.onChange {}
    seam.openScreen()
    seam.reveal(authenticated: true)
    seam.hide()
    await settled()
    guard let flow = SdkSyntheticFlows.last else {
        check(false, "no flow was made")
        return
    }
    check(flow.calls == ["make", "openScreen", "reveal(true)", "hide"], "the calls ran out of order: \(flow.calls)")
    check(!seam.screen.revealed && seam.revealedWords.isEmpty && seam.phraseToCopy.isEmpty,
          "a hide made after a reveal did not hide the words")

    seam.reveal(authenticated: true)
    await settled()
    check(seam.screen.revealed && seam.revealedWords == phrase.split(separator: " ").map(String.init) && seam.phraseToCopy == phrase,
          "a reveal did not show the words")

    // the reads answer from the flow's state, with no keychain call
    let before = keychain.counts.calls
    _ = seam.card
    _ = seam.screen
    _ = seam.revealedWords
    _ = seam.phraseToCopy
    _ = seam.checkWords(first: "synthetic", second: "one")
    _ = seam.reminder(currentEpoch: 1, claimOpenMillis: 0, epochBlocks: 0, claimable: false)
    _ = seam.fundsDisclaimer(at: "synthetic-place")
    check(keychain.counts.calls == before, "a read of the flow called the keychain")

    // the leaving's hide, the closing and the close run after the reveal, in order
    seam.setCaptureActive(true)
    seam.closeScreen()
    seam.close()
    await settled()
    check(Array(flow.calls.suffix(3)) == ["setCaptureActive(true)", "closeScreen", "close"] && flow.closed,
          "the flow closed out of order: \(flow.calls)")
    check(keychain.counts.mainThreadCalls == 0, "a keychain call ran on the main thread")
}

let scenario = CommandLine.arguments.dropFirst().first ?? ""
Task { @MainActor in
    switch scenario {
    case "main-actor":
        await mainActorScenario()
    case "order":
        await orderScenario()
    default:
        FileHandle.standardError.write("unknown scenario \(scenario)\n".data(using: .utf8)!)
        exit(2)
    }
    if failures.isEmpty {
        print("bittensor seam, \(scenario): \(checks) checks passed")
        exit(0)
    }
    for failure in failures {
        print("bittensor seam, \(scenario): \(failure)")
    }
    exit(1)
}
// the main run loop serves the main queue on the main thread
RunLoop.main.run()
