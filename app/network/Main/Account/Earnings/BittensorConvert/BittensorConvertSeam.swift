//
//  BittensorConvertSeam.swift
//  URnetwork
//
//  The door to the SDK's conversion of SN25α to TAO (sdk
//  BittensorConvertViewController): the balances, the estimate, the price limit,
//  what may be sent and what became of it are decided there. The screen reads
//  this value type, never a gomobile object, and a test or a preview hands it a
//  stand-in.
//

import Foundation
import URnetworkSdk

/// What the conversion shows (sdk BittensorConvertSnapshot). Holds no secret.
struct BittensorConvertInfo: Equatable {
    /// a sdk BittensorConvertScreen*
    var screen: String = SdkBittensorConvertScreenLoading
    // localization ids, "" for a slot that shows nothing (BittensorConvertText)
    var titleId: String = ""
    var bodyId: String = ""
    /// what the field holds, and when the sdk set it: the field takes the text
    /// only as this changes
    var amountText: String = ""
    var amountGeneration: Int64 = 0
    var canEdit = false
    var canUseMax = false
    // amounts ready to draw, with their unit; "" while not known
    var balanceText: String = ""
    var taoBalanceText: String = ""
    var priceText: String = ""
    var receiveText: String = ""
    var minimumText: String = ""
    var feeText: String = ""
    var estimating = false
    // the notes under the numbers
    var feeNoteId: String = ""
    var remainderNoteId: String = ""
    var remainderText: String = ""
    /// under the field, or the text of a state that has none of its own
    var errorId: String = ""
    var errorText: String = ""
    /// the one primary button, a sdk BittensorConvertAction*
    var action: String = ""
    var actionLabelId: String = ""
    var actionEnabled = false
    var busy = false
    var soldText: String = ""
    var receivedText: String = ""
    /// a sdk BittensorFundsDisclaimer*
    var fundsDisclaimer: String = SdkBittensorFundsDisclaimerNone
}

/// One conversion screen. Every call returns at once.
protocol BittensorConverting: AnyObject {
    var info: BittensorConvertInfo { get }
    /// on an arbitrary thread
    func onChange(_ handler: @escaping @Sendable () -> Void)
    func setAmount(_ text: String)
    func useMax()
    func confirm()
    func startOver()
    func checkNow()
    func close()
}

/// The sdk's controller on the signed-in device. It reads the payout key's
/// store, the key included, on its own goroutines. A conversion that was sent
/// goes on after a close, and the next one opened picks it up.
final class SdkBittensorConvert: NSObject, BittensorConverting, SdkBittensorConvertListenerProtocol {

    private let controller: SdkBittensorConvertViewController?
    private let stateLock = NSLock()
    private var subscription: SdkSubProtocol?
    private var handler: (@Sendable () -> Void)?

    init(device: SdkDeviceRemote, store: BittensorLocalKeyStore) {
        controller = SdkNewBittensorConvertViewController(device, store)
        super.init()
        let subscription = controller?.add(self)
        stateLock.withLock {
            self.subscription = subscription
        }
    }

    func onChange(_ handler: @escaping @Sendable () -> Void) {
        stateLock.withLock {
            self.handler = handler
        }
    }

    func bittensorConvertChanged(_ snapshot: SdkBittensorConvertSnapshot?) {
        let handler = stateLock.withLock { self.handler }
        handler?()
    }

    var info: BittensorConvertInfo {
        guard let snapshot = controller?.getSnapshot() else {
            return BittensorConvertInfo()
        }
        return BittensorConvertInfo(
            screen: snapshot.screen,
            titleId: snapshot.titleId,
            bodyId: snapshot.bodyId,
            amountText: snapshot.amountText,
            amountGeneration: snapshot.amountGeneration,
            canEdit: snapshot.canEdit,
            canUseMax: snapshot.canUseMax,
            balanceText: snapshot.balanceText,
            taoBalanceText: snapshot.taoBalanceText,
            priceText: snapshot.priceText,
            receiveText: snapshot.receiveText,
            minimumText: snapshot.minimumText,
            feeText: snapshot.feeText,
            estimating: snapshot.estimating,
            feeNoteId: snapshot.feeNoteId,
            remainderNoteId: snapshot.remainderNoteId,
            remainderText: snapshot.remainderText,
            errorId: snapshot.errorId,
            errorText: snapshot.errorText,
            action: snapshot.action,
            actionLabelId: snapshot.actionLabelId,
            actionEnabled: snapshot.actionEnabled,
            busy: snapshot.busy,
            soldText: snapshot.soldText,
            receivedText: snapshot.receivedText,
            fundsDisclaimer: snapshot.fundsDisclaimer
        )
    }

    func setAmount(_ text: String) {
        controller?.setAmount(text)
    }

    func useMax() {
        controller?.useMax()
    }

    func confirm() {
        controller?.confirm()
    }

    func startOver() {
        controller?.startOver()
    }

    func checkNow() {
        controller?.checkNow()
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
        controller?.close()
    }
}

/// A conversion that does nothing, for previews.
final class BittensorConvertPreview: BittensorConverting {
    var info = BittensorConvertInfo(
        screen: SdkBittensorConvertScreenForm,
        titleId: "bittensor_convert_title",
        bodyId: "bittensor_convert_body",
        canEdit: true,
        canUseMax: true,
        balanceText: "12.5 SN25α",
        taoBalanceText: "0.004 TAO",
        action: SdkBittensorConvertActionConfirm,
        actionLabelId: "bittensor_convert_confirm"
    )

    func onChange(_ handler: @escaping @Sendable () -> Void) {}
    func setAmount(_ text: String) {}
    func useMax() {}
    func confirm() {}
    func startOver() {}
    func checkNow() {}
    func close() {}
}
