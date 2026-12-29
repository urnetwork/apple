//
//  BittensorKeyFlowSeam.swift
//  URnetwork
//
//  The door to the SDK's payout key flow (sdk BittensorLocalKeyFlow): the state
//  model, what the card shows, and the rule that nothing signs until the phrase
//  is safe all live there, with their tests, so every app has the same ones. The
//  screens read value types from here, never gomobile objects, and a test or a
//  preview hands them a stand-in for the flow.
//

import Foundation
import URnetworkSdk

/// What the payout card shows (sdk BittensorLocalKeyCard). Holds no secret.
struct BittensorKeyCardInfo: Equatable {
    var state: String = SdkBittensorLocalKeyStateLoading
    var address: String = ""
    var storedAddress: String = ""
    var showsKeyPath = false
    var offersSetUp = false
    var offersSaveFirst = false
    var offersWallet = false
    var offersFinishSetup = false
    var offersKeyScreen = false
    var replacesPayoutWallet = false
    var ownerOnly = false
    var payoutsStartNextEpoch = false
    var backupReminder = false
    var keySaved = false
    var busy = false
    var linkGeneration: Int64 = 0
    var failureCode: String = ""
    var failureMessage: String = ""
    /// the disclaimer the card shows (sdk BittensorFundsDisclaimer*)
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone
    /// the disclaimer the claim cards show: at least its last sentence
    var claimFundsDisclaimer: String = SdkBittensorFundsDisclaimerFundsOnly
    /// the consent pays the key on this device (sdk PaysKeyOnThisDevice): the
    /// network has a coldkey before the wallet read lists one, so no card asks
    /// for a coldkey
    var paysKeyOnThisDevice = false
    /// the key on this device can sign a conversion (sdk OffersConvert): the
    /// card links to Convert to TAO
    var offersConvert = false
}

/// What the Key screen shows (sdk BittensorLocalKeyScreen). Holds no secret:
/// the words come only from revealedWords, while they show.
struct BittensorKeyScreenInfo: Equatable {
    var open = false
    var saveNow = false
    var address: String = ""
    var revealed = false
    /// while revealed, when the words hide by themselves
    var revealedUntilMillis: Int64 = 0
    var needsAuthentication = false
    var hiddenByCapture = false
    var confirming: String = SdkBittensorLocalKeyConfirmNone
    /// the confirmation's button asks for device authentication first:
    /// deleting a stored key
    var confirmNeedsAuthentication = false
    var firstWordPosition = 0
    var secondWordPosition = 0
    var wordsRejected = false
    var warnsTop200 = false
    var offersKeep = false
    var offersRetry = false
    var busy = false
    var done = false
    var failureCode: String = ""
    var failureMessage: String = ""
    /// the disclaimer the screen and its confirmations show (sdk
    /// BittensorFundsDisclaimer*)
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone
}

/// The two words as the user types them (sdk BittensorLocalKeyWordCheck):
/// sdk BittensorLocalKeyWord* for each field, and whether the button can act.
struct BittensorKeyWordCheckInfo: Equatable {
    var first: String = SdkBittensorLocalKeyWordEmpty
    var second: String = SdkBittensorLocalKeyWordEmpty
    var ready = false
}

/// What to do about the one reminder of an unsaved key (sdk
/// BittensorLocalKeyReminder).
struct BittensorKeyReminderInfo: Equatable {
    var action: String = SdkBittensorLocalKeyReminderNone
    var atMillis: Int64 = 0
}

protocol BittensorKeyFlowing: AnyObject {
    var card: BittensorKeyCardInfo { get }
    var screen: BittensorKeyScreenInfo { get }
    /// empty while hidden
    var revealedWords: [String] { get }
    /// "" while hidden, so there is no Copy then
    var phraseToCopy: String { get }

    /// on an arbitrary thread
    func onChange(_ handler: @escaping () -> Void)
    func reload()
    func setConsent(active: Bool, coldkeySs58: String, fromEpoch: Int64)
    func setConsentUnavailable()
    func setCurrentEpoch(_ currentEpoch: Int64)
    func setGuest(_ guest: Bool)
    func setTop200Registered(_ registered: Bool)

    func setUpPayouts(replaceConfirmed: Bool)
    func finishSetup(replaceConfirmed: Bool)
    func saveFirst(replaceConfirmed: Bool)
    func retrySaveNow()

    func openScreen()
    func closeScreen()
    func reveal(authenticated: Bool)
    func hide()
    func setCaptureActive(_ active: Bool)
    func confirmDelete()
    func confirmKeep()
    func cancelConfirmation()
    /// synchronous, and changes nothing
    func checkWords(first: String, second: String) -> BittensorKeyWordCheckInfo
    /// authenticated: the device's authentication passed, which deleting a
    /// stored key needs
    func submitWords(first: String, second: String, authenticated: Bool)

    func reminder(currentEpoch: Int64, claimOpenMillis: Int64, epochBlocks: Int64, claimable: Bool) -> BittensorKeyReminderInfo
    func reminderScheduled(atMillis: Int64)
    func reminderDelivered()

    /// the disclaimer a screen of the easy flows shows, for a sdk
    /// BittensorFundsDisclaimerPlace*: the seam convert and Top 200 use
    func fundsDisclaimer(at place: String) -> String

    func close()
}

/**
 * The SDK's flow, behind the payout key store's queue
 * (BittensorLocalKeyStore.queue). The flow reads the store, the Keychain, on
 * its caller's thread as it is made, and for a reload, the Key screen's
 * opening, a reveal and the start of a confirmation; each read is an xpc
 * round trip to securityd that can block for seconds, and on the main actor
 * it froze the app (factury crash/ios ROOT-CAUSES I2, the payout key's part).
 * So the flow is made, and every call that changes it is made, on that queue,
 * in the order the app makes them: a hide is never overtaken by a reveal made
 * before it. The flow publishes each change (bittensorLocalKeyFlowChanged),
 * and the model reads it again then. The reads (the card, the screen, the
 * words, the copy, the word check, the reminder and the disclaimers) answer
 * at once from the flow's state, as before; until the flow is made they
 * answer as no flow does, the card loading. The reminder's notes are
 * preferences, not the Keychain: they are written at once (noteNow), so the
 * reminder reads them back in order.
 */
final class SdkBittensorKeyFlow: NSObject, BittensorKeyFlowing, SdkBittensorLocalKeyFlowListenerProtocol {

    private let stateLock = NSLock()
    // made on the store's queue, with its subscription
    private var madeFlow: SdkBittensorLocalKeyFlow?
    private var subscription: SdkSubProtocol?
    private var handler: (() -> Void)?

    init(api: SdkApi?, networkId: String?, store: BittensorLocalKeyStore) {
        super.init()
        BittensorLocalKeyStore.queue.async {
            // its construction reads the store
            let flow = SdkNewBittensorLocalKeyFlow(api, networkId ?? "", store)
            let subscription = flow?.add(self)
            self.stateLock.withLock {
                self.madeFlow = flow
                self.subscription = subscription
            }
            // the model reads the flow it now has
            self.bittensorLocalKeyFlowChanged()
        }
    }

    /// The flow once made, whose reads answer from its state on any thread.
    private var flow: SdkBittensorLocalKeyFlow? {
        stateLock.withLock { madeFlow }
    }

    /// Runs `call` on the flow on the store's queue, after the calls made so
    /// far, the flow's construction first.
    private func onStoreQueue(_ call: @escaping (SdkBittensorLocalKeyFlow) -> Void) {
        BittensorLocalKeyStore.queue.async {
            if let flow = self.flow {
                call(flow)
            }
        }
    }

    /// Runs `call` on the flow at once, or on the store's queue once the flow
    /// is made.
    private func noteNow(_ call: @escaping (SdkBittensorLocalKeyFlow) -> Void) {
        if let flow {
            call(flow)
        } else {
            onStoreQueue(call)
        }
    }

    func onChange(_ handler: @escaping () -> Void) {
        stateLock.withLock {
            self.handler = handler
        }
    }

    func bittensorLocalKeyFlowChanged() {
        let handler = stateLock.withLock { self.handler }
        handler?()
    }

    var card: BittensorKeyCardInfo {
        guard let card = flow?.getCard() else {
            return BittensorKeyCardInfo()
        }
        return BittensorKeyCardInfo(
            state: card.state,
            address: card.address,
            storedAddress: card.storedAddress,
            showsKeyPath: card.showsKeyPath,
            offersSetUp: card.offersSetUp,
            offersSaveFirst: card.offersSaveFirst,
            offersWallet: card.offersWallet,
            offersFinishSetup: card.offersFinishSetup,
            offersKeyScreen: card.offersKeyScreen,
            replacesPayoutWallet: card.replacesPayoutWallet,
            ownerOnly: card.ownerOnly,
            payoutsStartNextEpoch: card.payoutsStartNextEpoch,
            backupReminder: card.backupReminder,
            keySaved: card.keySaved,
            busy: card.busy,
            linkGeneration: card.linkGeneration,
            failureCode: card.failureCode,
            failureMessage: card.failureMessage,
            fundsDisclaimer: card.fundsDisclaimer,
            claimFundsDisclaimer: card.claimFundsDisclaimer,
            paysKeyOnThisDevice: card.paysKeyOnThisDevice,
            offersConvert: card.offersConvert
        )
    }

    var screen: BittensorKeyScreenInfo {
        guard let screen = flow?.getScreen() else {
            return BittensorKeyScreenInfo()
        }
        return BittensorKeyScreenInfo(
            open: screen.open,
            saveNow: screen.saveNow,
            address: screen.address,
            revealed: screen.revealed,
            revealedUntilMillis: screen.revealedUntilMillis,
            needsAuthentication: screen.needsAuthentication,
            hiddenByCapture: screen.hiddenByCapture,
            confirming: screen.confirming,
            confirmNeedsAuthentication: screen.confirmNeedsAuthentication,
            firstWordPosition: screen.firstWordPosition,
            secondWordPosition: screen.secondWordPosition,
            wordsRejected: screen.wordsRejected,
            warnsTop200: screen.warnsTop200,
            offersKeep: screen.offersKeep,
            offersRetry: screen.offersRetry,
            busy: screen.busy,
            done: screen.done,
            failureCode: screen.failureCode,
            failureMessage: screen.failureMessage,
            fundsDisclaimer: screen.fundsDisclaimer
        )
    }

    var revealedWords: [String] {
        guard let list = flow?.revealedWords() else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }

    var phraseToCopy: String {
        flow?.phraseToCopy() ?? ""
    }

    func reload() {
        onStoreQueue { $0.reload() }
    }

    func setConsent(active: Bool, coldkeySs58: String, fromEpoch: Int64) {
        onStoreQueue { $0.setConsent(active, coldkeySs58: coldkeySs58, fromEpoch: fromEpoch) }
    }

    func setConsentUnavailable() {
        onStoreQueue { $0.setConsentUnavailable() }
    }

    func setCurrentEpoch(_ currentEpoch: Int64) {
        onStoreQueue { $0.setCurrentEpoch(currentEpoch) }
    }

    func setGuest(_ guest: Bool) {
        onStoreQueue { $0.setGuest(guest) }
    }

    func setTop200Registered(_ registered: Bool) {
        onStoreQueue { $0.setTop200Registered(registered) }
    }

    func setUpPayouts(replaceConfirmed: Bool) {
        onStoreQueue { $0.setUpPayouts(replaceConfirmed) }
    }

    func finishSetup(replaceConfirmed: Bool) {
        onStoreQueue { $0.finishSetup(replaceConfirmed) }
    }

    func saveFirst(replaceConfirmed: Bool) {
        onStoreQueue { $0.saveFirst(replaceConfirmed) }
    }

    func retrySaveNow() {
        onStoreQueue { $0.retrySaveNow() }
    }

    func openScreen() {
        onStoreQueue { $0.openScreen() }
    }

    func closeScreen() {
        onStoreQueue { $0.closeScreen() }
    }

    func reveal(authenticated: Bool) {
        onStoreQueue { $0.reveal(authenticated) }
    }

    func hide() {
        onStoreQueue { $0.hide() }
    }

    func setCaptureActive(_ active: Bool) {
        onStoreQueue { $0.setCaptureActive(active) }
    }

    func confirmDelete() {
        onStoreQueue { $0.confirmDelete() }
    }

    func confirmKeep() {
        onStoreQueue { $0.confirmKeep() }
    }

    func cancelConfirmation() {
        onStoreQueue { $0.cancelConfirmation() }
    }

    func checkWords(first: String, second: String) -> BittensorKeyWordCheckInfo {
        guard let check = flow?.checkWords(first, secondWord: second) else {
            return BittensorKeyWordCheckInfo()
        }
        return BittensorKeyWordCheckInfo(first: check.first, second: check.second, ready: check.ready)
    }

    func submitWords(first: String, second: String, authenticated: Bool) {
        onStoreQueue { $0.submitWords(first, secondWord: second, authenticated: authenticated) }
    }

    func reminder(currentEpoch: Int64, claimOpenMillis: Int64, epochBlocks: Int64, claimable: Bool) -> BittensorKeyReminderInfo {
        guard let reminder = flow?.reminder(currentEpoch, claimOpenMillis: claimOpenMillis, epochBlocks: epochBlocks, claimable: claimable) else {
            return BittensorKeyReminderInfo()
        }
        return BittensorKeyReminderInfo(action: reminder.action, atMillis: reminder.atMillis)
    }

    func reminderScheduled(atMillis: Int64) {
        noteNow { $0.reminderScheduled(atMillis) }
    }

    func reminderDelivered() {
        noteNow { $0.reminderDelivered() }
    }

    func fundsDisclaimer(at place: String) -> String {
        flow?.fundsDisclaimer(at: place) ?? SdkBittensorFundsDisclaimerNone
    }

    /// After the calls made so far: the subscription closes, then the flow.
    func close() {
        BittensorLocalKeyStore.queue.async {
            let (flow, subscription) = self.stateLock.withLock { () -> (SdkBittensorLocalKeyFlow?, SdkSubProtocol?) in
                let closing = (self.madeFlow, self.subscription)
                self.subscription = nil
                return closing
            }
            subscription?.close()
            flow?.close()
        }
    }
}

/// Canned states for previews. A real phrase never reaches a preview.
final class BittensorKeyPreviewFlow: BittensorKeyFlowing {

    var card = BittensorKeyCardInfo(state: SdkBittensorLocalKeyStateNone, showsKeyPath: true, offersSetUp: true, offersSaveFirst: true, offersWallet: true)
    var screen = BittensorKeyScreenInfo()
    var revealedWords: [String] = []
    var phraseToCopy = ""

    func onChange(_ handler: @escaping () -> Void) {}
    func reload() {}
    func setConsent(active: Bool, coldkeySs58: String, fromEpoch: Int64) {}
    func setConsentUnavailable() {}
    func setCurrentEpoch(_ currentEpoch: Int64) {}
    func setGuest(_ guest: Bool) {}
    func setTop200Registered(_ registered: Bool) {}
    func setUpPayouts(replaceConfirmed: Bool) {}
    func finishSetup(replaceConfirmed: Bool) {}
    func saveFirst(replaceConfirmed: Bool) {}
    func retrySaveNow() {}
    func openScreen() {}
    func closeScreen() {}
    func reveal(authenticated: Bool) {}
    func hide() {}
    func setCaptureActive(_ active: Bool) {}
    func confirmDelete() {}
    func confirmKeep() {}
    func cancelConfirmation() {}
    func checkWords(first: String, second: String) -> BittensorKeyWordCheckInfo { BittensorKeyWordCheckInfo() }
    func submitWords(first: String, second: String, authenticated: Bool) {}
    func reminder(currentEpoch: Int64, claimOpenMillis: Int64, epochBlocks: Int64, claimable: Bool) -> BittensorKeyReminderInfo {
        BittensorKeyReminderInfo()
    }
    func reminderScheduled(atMillis: Int64) {}
    func reminderDelivered() {}
    func fundsDisclaimer(at place: String) -> String { SdkBittensorFundsDisclaimerNone }
    func close() {}
}
