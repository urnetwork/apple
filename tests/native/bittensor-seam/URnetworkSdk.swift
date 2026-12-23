// A synthetic URnetworkSdk with the payout key flow as the app's seam and
// store see it (Sdk.objc.h, BittensorLocalKeyFlow): the flow reads the store
// on its caller's thread as it is made and for a reload, the Key screen's
// opening, a reveal and a confirmation's start, as the sdk's does, publishes
// each change to its listeners, and records the calls it was made in order.
// Its rules are a sketch: the seam's queue and order are what
// test-bittensor-seam_test.go checks. Synthetic values only.

import Foundation

public let SdkBittensorLocalKeyStoreUnavailable = "synthetic-unavailable"
public let SdkBittensorLocalKeyStateLoading = "loading"
public let SdkBittensorLocalKeyStateNone = "none"
public let SdkBittensorLocalKeyStateStored = "stored"
public let SdkBittensorLocalKeyConfirmNone = ""
public let SdkBittensorLocalKeyConfirmKeep = "keep"
public let SdkBittensorLocalKeyConfirmDelete = "delete"
public let SdkBittensorLocalKeyWordEmpty = "empty"
public let SdkBittensorLocalKeyReminderNone = "none"
public let SdkBittensorFundsDisclaimerNone = "none"
public let SdkBittensorFundsDisclaimerFundsOnly = "funds-only"
public let SdkBittensorFundsDisclaimerFull = "full"

public final class SdkApi {}

public protocol SdkSubProtocol: AnyObject {
    func close()
}

public protocol SdkBittensorLocalKeyFlowListenerProtocol: AnyObject {
    func bittensorLocalKeyFlowChanged()
}

public protocol SdkBittensorLocalKeyStoreProtocol: AnyObject {
    func addKey(_ networkId: String?, mnemonic: String?, address: String?) -> Bool
    func keyPhrase(_ networkId: String?) -> String
    func keyAddress(_ networkId: String?) -> String
    func deleteKey(_ networkId: String?) -> Bool
    func readNote(_ networkId: String?, name: String?) -> String
    func writeNote(_ networkId: String?, name: String?, value: String?)
}

public final class SdkStringList {
    private let values: [String]

    init(_ values: [String]) {
        self.values = values
    }

    public func len() -> Int {
        values.count
    }

    public func get(_ index: Int) -> String {
        values[index]
    }
}

public final class SdkBittensorLocalKeyCard {
    public var state = SdkBittensorLocalKeyStateNone
    public var address = ""
    public var storedAddress = ""
    public var showsKeyPath = false
    public var offersSetUp = false
    public var offersSaveFirst = false
    public var offersWallet = false
    public var offersFinishSetup = false
    public var offersKeyScreen = false
    public var replacesPayoutWallet = false
    public var ownerOnly = false
    public var payoutsStartNextEpoch = false
    public var backupReminder = false
    public var keySaved = false
    public var busy = false
    public var linkGeneration: Int64 = 0
    public var failureCode = ""
    public var failureMessage = ""
    public var fundsDisclaimer = SdkBittensorFundsDisclaimerNone
    public var claimFundsDisclaimer = SdkBittensorFundsDisclaimerFundsOnly
    public var paysKeyOnThisDevice = false
    public var offersConvert = false
}

public final class SdkBittensorLocalKeyScreen {
    public var open = false
    public var saveNow = false
    public var address = ""
    public var revealed = false
    public var revealedUntilMillis: Int64 = 0
    public var needsAuthentication = false
    public var hiddenByCapture = false
    public var confirming = SdkBittensorLocalKeyConfirmNone
    public var confirmNeedsAuthentication = false
    public var firstWordPosition = 0
    public var secondWordPosition = 0
    public var wordsRejected = false
    public var warnsTop200 = false
    public var offersKeep = false
    public var offersRetry = false
    public var busy = false
    public var done = false
    public var failureCode = ""
    public var failureMessage = ""
    public var fundsDisclaimer = SdkBittensorFundsDisclaimerNone
}

public final class SdkBittensorLocalKeyWordCheck {
    public var first = SdkBittensorLocalKeyWordEmpty
    public var second = SdkBittensorLocalKeyWordEmpty
    public var ready = false
}

public final class SdkBittensorLocalKeyReminder {
    public var action = SdkBittensorLocalKeyReminderNone
    public var atMillis: Int64 = 0
}

private final class SyntheticSub: SdkSubProtocol {
    private let closing: () -> Void

    init(_ closing: @escaping () -> Void) {
        self.closing = closing
    }

    func close() {
        closing()
    }
}

/// The flows made, the last one last, for a test to look into.
public enum SdkSyntheticFlows {
    private static let lock = NSLock()
    private static var made: [SdkBittensorLocalKeyFlow] = []

    static func add(_ flow: SdkBittensorLocalKeyFlow) {
        lock.lock()
        defer { lock.unlock() }
        made.append(flow)
    }

    public static var last: SdkBittensorLocalKeyFlow? {
        lock.lock()
        defer { lock.unlock() }
        return made.last
    }
}

public final class SdkBittensorLocalKeyFlow {
    private let networkId: String
    private let store: SdkBittensorLocalKeyStoreProtocol?
    private let stateLock = NSLock()
    private var listeners: [Int: SdkBittensorLocalKeyFlowListenerProtocol] = [:]
    private var nextListener = 0
    private var storedAddress = ""
    private var screenOpen = false
    private var revealedPhrase: String?
    private var confirming = SdkBittensorLocalKeyConfirmNone
    private var callLog: [String] = []
    private var closedFlow = false

    init(networkId: String, store: SdkBittensorLocalKeyStoreProtocol?) {
        self.networkId = networkId
        self.store = store
        record("make")
        storedAddress = store?.keyAddress(networkId) ?? ""
    }

    /// The calls made to the flow, in order.
    public var calls: [String] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return callLog
    }

    public var closed: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return closedFlow
    }

    private func record(_ call: String) {
        stateLock.lock()
        defer { stateLock.unlock() }
        callLog.append(call)
    }

    private func publish() {
        stateLock.lock()
        let notified = Array(listeners.values)
        stateLock.unlock()
        for listener in notified {
            listener.bittensorLocalKeyFlowChanged()
        }
    }

    private func change(_ call: String, _ update: () -> Void = {}) {
        record(call)
        stateLock.lock()
        update()
        stateLock.unlock()
        publish()
    }

    public func add(_ listener: SdkBittensorLocalKeyFlowListenerProtocol?) -> SdkSubProtocol? {
        guard let listener else {
            return nil
        }
        stateLock.lock()
        let id = nextListener
        nextListener += 1
        listeners[id] = listener
        stateLock.unlock()
        return SyntheticSub { [weak self] in
            guard let self else {
                return
            }
            self.stateLock.lock()
            self.listeners.removeValue(forKey: id)
            self.stateLock.unlock()
        }
    }

    public func getCard() -> SdkBittensorLocalKeyCard? {
        stateLock.lock()
        defer { stateLock.unlock() }
        let card = SdkBittensorLocalKeyCard()
        card.state = storedAddress.isEmpty ? SdkBittensorLocalKeyStateNone : SdkBittensorLocalKeyStateStored
        card.storedAddress = storedAddress
        card.address = storedAddress
        return card
    }

    public func getScreen() -> SdkBittensorLocalKeyScreen? {
        stateLock.lock()
        defer { stateLock.unlock() }
        let screen = SdkBittensorLocalKeyScreen()
        screen.open = screenOpen
        screen.revealed = revealedPhrase != nil
        screen.confirming = confirming
        screen.address = storedAddress
        return screen
    }

    public func revealedWords() -> SdkStringList? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return SdkStringList(revealedPhrase.map { $0.split(separator: " ").map(String.init) } ?? [])
    }

    public func phraseToCopy() -> String {
        stateLock.lock()
        defer { stateLock.unlock() }
        return revealedPhrase ?? ""
    }

    // reads the store on the caller's thread, as the sdk's does
    public func reload() {
        let address = store?.keyAddress(networkId) ?? ""
        change("reload") { storedAddress = address }
    }

    public func openScreen() {
        let address = store?.keyAddress(networkId) ?? ""
        change("openScreen") {
            storedAddress = address
            screenOpen = true
        }
    }

    public func reveal(_ authenticated: Bool) {
        stateLock.lock()
        let mayReveal = screenOpen && authenticated
        stateLock.unlock()
        let phrase = mayReveal ? (store?.keyPhrase(networkId) ?? "") : ""
        change("reveal(\(authenticated))") {
            if !phrase.isEmpty {
                revealedPhrase = phrase
            }
        }
    }

    public func confirmKeep() {
        _ = store?.keyPhrase(networkId)
        change("confirmKeep") {
            revealedPhrase = nil
            confirming = SdkBittensorLocalKeyConfirmKeep
        }
    }

    public func confirmDelete() {
        _ = store?.keyPhrase(networkId)
        change("confirmDelete") {
            revealedPhrase = nil
            confirming = SdkBittensorLocalKeyConfirmDelete
        }
    }

    public func hide() {
        change("hide") { revealedPhrase = nil }
    }

    public func closeScreen() {
        change("closeScreen") {
            screenOpen = false
            revealedPhrase = nil
            confirming = SdkBittensorLocalKeyConfirmNone
        }
    }

    public func cancelConfirmation() {
        change("cancelConfirmation") { confirming = SdkBittensorLocalKeyConfirmNone }
    }

    public func setConsent(_ active: Bool, coldkeySs58: String?, fromEpoch: Int64) {
        change("setConsent(\(active))")
    }

    public func setConsentUnavailable() {
        change("setConsentUnavailable")
    }

    public func setCurrentEpoch(_ currentEpoch: Int64) {
        change("setCurrentEpoch(\(currentEpoch))")
    }

    public func setGuest(_ guest: Bool) {
        change("setGuest(\(guest))")
    }

    public func setTop200Registered(_ registered: Bool) {
        change("setTop200Registered(\(registered))")
    }

    public func setUpPayouts(_ replaceConfirmed: Bool) {
        change("setUpPayouts(\(replaceConfirmed))")
    }

    public func finishSetup(_ replaceConfirmed: Bool) {
        change("finishSetup(\(replaceConfirmed))")
    }

    public func saveFirst(_ replaceConfirmed: Bool) {
        change("saveFirst(\(replaceConfirmed))")
    }

    public func retrySaveNow() {
        change("retrySaveNow")
    }

    public func setCaptureActive(_ active: Bool) {
        change("setCaptureActive(\(active))") {
            if active {
                revealedPhrase = nil
            }
        }
    }

    public func checkWords(_ firstWord: String?, secondWord: String?) -> SdkBittensorLocalKeyWordCheck? {
        SdkBittensorLocalKeyWordCheck()
    }

    public func submitWords(_ firstWord: String?, secondWord: String?, authenticated: Bool) {
        change("submitWords(\(authenticated))")
    }

    public func reminder(_ currentEpoch: Int64, claimOpenMillis: Int64, epochBlocks: Int64, claimable: Bool) -> SdkBittensorLocalKeyReminder? {
        SdkBittensorLocalKeyReminder()
    }

    public func reminderScheduled(_ atMillis: Int64) {
        record("reminderScheduled(\(atMillis))")
        store?.writeNote(networkId, name: "reminder-at-millis", value: String(atMillis))
    }

    public func reminderDelivered() {
        record("reminderDelivered")
    }

    public func fundsDisclaimer(at place: String?) -> String {
        SdkBittensorFundsDisclaimerFundsOnly
    }

    public func needsBackup() -> Bool {
        let address = store?.keyAddress(networkId) ?? ""
        return !address.isEmpty && store?.readNote(networkId, name: "saved-address") != address
    }

    public func forgetNetwork() -> Bool {
        _ = store?.deleteKey(networkId)
        change("forgetNetwork") { storedAddress = "" }
        return true
    }

    public func close() {
        change("close") { closedFlow = true }
    }
}

public func SdkNewBittensorLocalKeyFlow(_ api: SdkApi?, _ networkId: String?, _ store: SdkBittensorLocalKeyStoreProtocol?) -> SdkBittensorLocalKeyFlow? {
    let flow = SdkBittensorLocalKeyFlow(networkId: networkId ?? "", store: store)
    SdkSyntheticFlows.add(flow)
    return flow
}
