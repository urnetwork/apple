//
//  Top200ClaimSeam.swift
//  URnetwork
//
//  The door to the SDK's one-tap Top 200 claim (sdk SnFleetClaimViewController):
//  every step, what may be tapped and what each state says are decided there,
//  so every app has the same ones. The screens read this value type, never a
//  gomobile object, and a test or a preview hands them a stand-in.
//

import Foundation
import URnetworkSdk

/// What the claim shows (sdk SnFleetClaimSnapshot). Holds no secret.
struct Top200ClaimInfo: Equatable {
    /// false until the first answer or failure: the skeleton
    var loaded = false
    /// a sdk SnFleetClaimScreen*
    var screen: String = SdkSnFleetClaimScreenLoading
    // localization ids, "" for a slot that shows nothing (Top200ClaimText)
    var titleId: String = ""
    var bodyId: String = ""
    var detailId: String = ""
    var warningId: String = ""
    /// the one primary button, a sdk SnFleetClaimAction*
    var action: String = SdkSnFleetClaimActionNone
    var actionLabelId: String = ""
    var actionEnabled = false
    /// the Earnings tile's button is the one tap too; otherwise it only opens
    /// the Top 200 screen
    var tileTaps = false
    var busy = false
    // what the texts take
    var dateMillis: Int64 = 0
    var amountText: String = ""
    var addressText: String = ""
    var soldText: String = ""
    var receivedText: String = ""
    var showsProgress = false
    var chosen: Int64 = 0
    var ready: Int64 = 0
    var bound: Int64 = 0
    var stillToUpdate: Int64 = 0
    // the wallet path
    var walletMessage: String = ""
    var walletAddress: String = ""
    var walletCommand: String = ""
    var guideUrl: String = ""
    // this device's own place in the spot
    var deviceTextId: String = ""
    var deviceDateMillis: Int64 = 0
    var deviceAction: String = SdkSnFleetClaimDeviceActionNone
    var deviceActionLabelId: String = ""
    var deviceBusy = false
    // the one local notification
    var remindKnown = false
    var remindAtMillis: Int64 = 0
    /// a sdk BittensorFundsDisclaimer*
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone

    /// The Earnings tile has room for the texts, not for an address or a
    /// command a text points at: such a state is read on the Top 200 screen.
    var fitsTile: Bool {
        addressText.isEmpty && walletCommand.isEmpty
    }
}

/// The claim of one signed-in device. Every call returns at once.
protocol Top200Claiming: AnyObject {
    var info: Top200ClaimInfo { get }
    /// on an arbitrary thread
    func onChange(_ handler: @escaping @Sendable () -> Void)
    func setScreenVisible(_ visible: Bool)
    func checkNow()
    func tap()
    func submitWalletSignature(_ signature: String)
    func leave()
    func rejoin()
    func close()
}

/// The sdk's controller on the signed-in device. It keeps the store, and calls
/// it on its own goroutines.
final class SdkTop200Claim: NSObject, Top200Claiming, SdkSnFleetClaimListenerProtocol {

    private let controller: SdkSnFleetClaimViewController
    private let stateLock = NSLock()
    private var subscription: SdkSubProtocol?
    private var handler: (@Sendable () -> Void)?

    init?(device: SdkDeviceRemote, store: SnFleetSpotKeyStore) {
        guard let controller = SdkNewSnFleetClaimViewController(device, store) else {
            return nil
        }
        self.controller = controller
        super.init()
        let subscription = controller.add(self)
        stateLock.withLock {
            self.subscription = subscription
        }
    }

    func onChange(_ handler: @escaping @Sendable () -> Void) {
        stateLock.withLock {
            self.handler = handler
        }
    }

    func snFleetClaimChanged(_ snapshot: SdkSnFleetClaimSnapshot?) {
        let handler = stateLock.withLock { self.handler }
        handler?()
    }

    var info: Top200ClaimInfo {
        guard let snapshot = controller.getSnapshot() else {
            return Top200ClaimInfo()
        }
        return Top200ClaimInfo(
            loaded: snapshot.loaded,
            screen: snapshot.screen,
            titleId: snapshot.titleId,
            bodyId: snapshot.bodyId,
            detailId: snapshot.detailId,
            warningId: snapshot.warningId,
            action: snapshot.action,
            actionLabelId: snapshot.actionLabelId,
            actionEnabled: snapshot.actionEnabled,
            tileTaps: snapshot.tileTaps,
            busy: snapshot.busy,
            dateMillis: snapshot.dateMillis,
            amountText: snapshot.amountText,
            addressText: snapshot.addressText,
            soldText: snapshot.soldText,
            receivedText: snapshot.receivedText,
            showsProgress: snapshot.showsProgress,
            chosen: snapshot.chosen,
            ready: snapshot.ready,
            bound: snapshot.bound,
            stillToUpdate: snapshot.stillToUpdate,
            walletMessage: snapshot.walletMessage,
            walletAddress: snapshot.walletAddress,
            walletCommand: snapshot.walletCommand,
            guideUrl: snapshot.guideUrl,
            deviceTextId: snapshot.deviceTextId,
            deviceDateMillis: snapshot.deviceDateMillis,
            deviceAction: snapshot.deviceAction,
            deviceActionLabelId: snapshot.deviceActionLabelId,
            deviceBusy: snapshot.deviceBusy,
            remindKnown: snapshot.remindKnown,
            remindAtMillis: snapshot.remindAtMillis,
            fundsDisclaimer: snapshot.fundsDisclaimer
        )
    }

    func setScreenVisible(_ visible: Bool) {
        controller.setScreenVisible(visible)
    }

    func checkNow() {
        controller.checkNow()
    }

    func tap() {
        controller.tap()
    }

    func submitWalletSignature(_ signature: String) {
        controller.submitWalletSignature(signature)
    }

    func leave() {
        controller.leave()
    }

    func rejoin() {
        controller.rejoin()
    }

    /// The listener first, then the controller: neither keeps this alive after.
    func close() {
        let subscription = stateLock.withLock { () -> SdkSubProtocol? in
            let subscription = self.subscription
            self.subscription = nil
            self.handler = nil
            return subscription
        }
        subscription?.close()
        controller.close()
    }
}
