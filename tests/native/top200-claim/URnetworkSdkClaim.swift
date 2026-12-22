// The one-tap Top 200 claim and Convert to TAO as the app's seams see them (sdk
// SnFleetClaimViewController, BittensorConvertViewController), beside the
// synthetic payout key flow of tests/native/bittensor-seam, in one synthetic
// URnetworkSdk. The controllers decide nothing: a scenario sets the snapshot,
// and they record the calls they get. Synthetic values only.

import Foundation

public let SdkSnFleetClaimScreenLoading = "loading"
public let SdkSnFleetClaimActionNone = ""
public let SdkSnFleetClaimDeviceActionNone = ""
public let SdkSnFleetClaimReminderTitleId = "top200_claim_reminder_title"
public let SdkSnFleetClaimReminderBodyId = "top200_claim_reminder_body"

public let SdkBittensorConvertScreenLoading = "loading"
public let SdkBittensorConvertScreenForm = "form"
public let SdkBittensorConvertActionConfirm = "confirm"

public final class SdkDeviceRemote {
    public init() {}
}

/// One listener's subscription. The payout key's file has its own, in the same
/// module.
final class SyntheticClaimSub: SdkSubProtocol {
    private let closed: () -> Void

    init(_ closed: @escaping () -> Void) {
        self.closed = closed
    }

    func close() {
        closed()
    }
}

// MARK: the claim

public protocol SdkSnFleetClaimStoreProtocol: AnyObject {
    func loadSnFleetHotkeySeed(_ networkId: String?) -> String
    func saveSnFleetHotkeySeed(_ networkId: String?, seedHex: String?) -> Bool
    func loadSnFleetColdkeyPhrase(_ networkId: String?) -> String
}

public protocol SdkSnFleetClaimListenerProtocol: AnyObject {
    func snFleetClaimChanged(_ snapshot: SdkSnFleetClaimSnapshot?)
}

public final class SdkSnFleetClaimSnapshot {
    public init() {}
    public var loaded = false
    public var screen = SdkSnFleetClaimScreenLoading
    public var titleId = ""
    public var bodyId = ""
    public var detailId = ""
    public var warningId = ""
    public var action = ""
    public var actionLabelId = ""
    public var actionEnabled = false
    public var tileTaps = false
    public var busy = false
    public var dateMillis: Int64 = 0
    public var amountText = ""
    public var addressText = ""
    public var soldText = ""
    public var receivedText = ""
    public var showsProgress = false
    public var chosen: Int64 = 0
    public var ready: Int64 = 0
    public var bound: Int64 = 0
    public var stillToUpdate: Int64 = 0
    public var walletMessage = ""
    public var walletAddress = ""
    public var walletCommand = ""
    public var guideUrl = ""
    public var deviceTextId = ""
    public var deviceDateMillis: Int64 = 0
    public var deviceAction = ""
    public var deviceActionLabelId = ""
    public var deviceBusy = false
    public var remindKnown = false
    public var remindAtMillis: Int64 = 0
    public var fundsDisclaimer = SdkBittensorFundsDisclaimerNone
}

public final class SdkSnFleetClaimViewController {
    /// every controller made, in order
    public static var made: [SdkSnFleetClaimViewController] = []

    public var snapshot = SdkSnFleetClaimSnapshot()
    public private(set) var calls: [String] = []
    private var listener: SdkSnFleetClaimListenerProtocol?

    public func publish() {
        listener?.snFleetClaimChanged(snapshot)
    }

    public func getSnapshot() -> SdkSnFleetClaimSnapshot? {
        snapshot
    }

    public func add(_ listener: SdkSnFleetClaimListenerProtocol?) -> SdkSubProtocol? {
        self.listener = listener
        return SyntheticClaimSub { [weak self] in
            self?.calls.append("unlisten")
            self?.listener = nil
        }
    }

    public func setScreenVisible(_ visible: Bool) {
        calls.append("visible(\(visible))")
    }

    public func checkNow() {
        calls.append("checkNow")
    }

    public func tap() {
        calls.append("tap")
    }

    public func submitWalletSignature(_ signature: String?) {
        calls.append("signature(\(signature ?? ""))")
    }

    public func leave() {
        calls.append("leave")
    }

    public func rejoin() {
        calls.append("rejoin")
    }

    public func close() {
        calls.append("close")
    }
}

public func SdkNewSnFleetClaimViewController(_ device: SdkDeviceRemote?, _ store: SdkSnFleetClaimStoreProtocol?) -> SdkSnFleetClaimViewController? {
    let controller = SdkSnFleetClaimViewController()
    SdkSnFleetClaimViewController.made.append(controller)
    return controller
}

// MARK: the conversion

public protocol SdkBittensorConvertListenerProtocol: AnyObject {
    func bittensorConvertChanged(_ snapshot: SdkBittensorConvertSnapshot?)
}

public final class SdkBittensorConvertSnapshot {
    public init() {}
    public var screen = SdkBittensorConvertScreenLoading
    public var titleId = ""
    public var bodyId = ""
    public var amountText = ""
    public var amountGeneration: Int64 = 0
    public var canEdit = false
    public var canUseMax = false
    public var balanceText = ""
    public var taoBalanceText = ""
    public var priceText = ""
    public var receiveText = ""
    public var minimumText = ""
    public var feeText = ""
    public var estimating = false
    public var feeNoteId = ""
    public var remainderNoteId = ""
    public var remainderText = ""
    public var errorId = ""
    public var errorText = ""
    public var action = ""
    public var actionLabelId = ""
    public var actionEnabled = false
    public var busy = false
    public var soldText = ""
    public var receivedText = ""
    public var fundsDisclaimer = SdkBittensorFundsDisclaimerNone
}

public final class SdkBittensorConvertViewController {
    /// every controller made, in order
    public static var made: [SdkBittensorConvertViewController] = []

    public var snapshot = SdkBittensorConvertSnapshot()
    public private(set) var calls: [String] = []
    private var listener: SdkBittensorConvertListenerProtocol?

    public func publish() {
        listener?.bittensorConvertChanged(snapshot)
    }

    public func getSnapshot() -> SdkBittensorConvertSnapshot? {
        snapshot
    }

    public func add(_ listener: SdkBittensorConvertListenerProtocol?) -> SdkSubProtocol? {
        self.listener = listener
        return SyntheticClaimSub { [weak self] in
            self?.calls.append("unlisten")
            self?.listener = nil
        }
    }

    public func setAmount(_ text: String?) {
        calls.append("amount(\(text ?? ""))")
    }

    public func useMax() {
        calls.append("max")
    }

    public func confirm() {
        calls.append("confirm")
    }

    public func startOver() {
        calls.append("startOver")
    }

    public func checkNow() {
        calls.append("checkNow")
    }

    public func close() {
        calls.append("close")
    }
}

public func SdkNewBittensorConvertViewController(_ device: SdkDeviceRemote?, _ store: SdkBittensorLocalKeyStoreProtocol?) -> SdkBittensorConvertViewController? {
    let controller = SdkBittensorConvertViewController()
    SdkBittensorConvertViewController.made.append(controller)
    return controller
}
