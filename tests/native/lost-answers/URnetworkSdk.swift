import Foundation

// A synthetic sdk with the names and types that gomobile gives the calls under
// test: an error's domain is its kind (SdkApiErrorKind*).

public let SdkApiErrorKindOutcomeUnknown = "outcome_unknown"
public let SdkApiErrorKindInProgress = "in_progress"
public let SdkApiErrorKindNotSent = "not_sent"
public let SdkApiErrorKindRetryShortly = "retry_shortly"
public let SdkApiErrorKindFailed = "failed"
public func SdkApiErrorKindFor(_ err: Error?) -> String { (err as NSError?)?.domain ?? "" }
public func SdkApiErrorRetryAfterMillisFor(_ err: Error?) -> Int64 { 0 }
public func SdkPasswordLongEnough(_ password: String?) -> Bool { 12 <= (password ?? "").count }

public class SdkApi: NSObject {}

public class SdkWalletAuthArgs: NSObject {
    public var signature = ""
}

public class SdkNetworkCreateArgs: NSObject {
    public var userName = ""
    public var networkName = ""
    public var terms = false
    public var productUpdatesOptOut = false
    public var verifyOtpNumeric = false
    public var userAuth = ""
    public var password = ""
    public var authJwt = ""
    public var authJwtType = ""
    public var walletAuth: SdkWalletAuthArgs?
    public var resultErrors = false
    public var referralCode = ""

    /// The request's body, which the sdk compares byte for byte.
    public var body: String {
        [networkName, "\(terms)", "\(productUpdatesOptOut)", userAuth, password, authJwt, authJwtType,
         walletAuth?.signature ?? "", referralCode].joined(separator: "|")
    }
}

public class SdkAuthLoginArgs: NSObject {
    public var userAuth = ""
    public var authJwt = ""
    public var authJwtType = ""
}

public class SdkAuthLoginResult: NSObject {}

public class SdkPendingSignUp: NSObject {
    public var remainingMillis: Int64 = 0
    public var productUpdatesOptOut = false
    public var referralCode = ""
    public var userAuth = ""
    public var networkName = ""
}

public protocol SdkSubProtocol {
    func close()
}

public protocol SdkNetworkNameCheckListenerProtocol {
    func networkNameCheckChanged(_ snapshot: SdkNetworkNameCheckSnapshot?)
}

public let SdkNetworkNameCheckStateEmpty = "empty"
public let SdkNetworkNameCheckStateChecking = "checking"
public let SdkNetworkNameCheckStateAvailable = "available"
public let SdkNetworkNameCheckStateUnavailable = "unavailable"
public let SdkNetworkNameCheckStateFailed = "failed"

public class SdkNetworkNameCheckSnapshot: NSObject {
    public var state = SdkNetworkNameCheckStateEmpty
    public var allowsCreate = false
}

/// The names that a person asked the server about.
public var checkedNames: [String] = []

public class SdkNetworkNameValidationViewController: NSObject {
    private var name = ""
    public init?(_ api: SdkApi?) {}
    public func add(_ listener: SdkNetworkNameCheckListenerProtocol?) -> SdkSubProtocol? { nil }
    public func setNetworkName(_ name: String?) {
        self.name = name ?? ""
        checkedNames.append(self.name)
    }
    public func getNetworkNameCheck() -> SdkNetworkNameCheckSnapshot? {
        let snapshot = SdkNetworkNameCheckSnapshot()
        snapshot.allowsCreate = 6 <= name.count
        snapshot.state = snapshot.allowsCreate ? SdkNetworkNameCheckStateAvailable : SdkNetworkNameCheckStateEmpty
        return snapshot
    }
    public func close() {}
}

// MARK: the email change

public let SdkRecheckOutcomeDone = "done"
public let SdkRecheckOutcomeNotDone = "not_done"
public let SdkRecheckOutcomeUnknown = "outcome_unknown"
public func SdkValidateEmailChangeAddress(_ address: String?) -> String { "" }
public let SdkAuthEmailChangeErrorCodeOwnerOnly = "owner_only"
public let SdkAuthEmailChangeErrorCodeNoEmail = "no_email"
public let SdkAuthEmailChangeErrorCodeEmailUnverified = "email_unverified"
public let SdkAuthEmailChangeErrorCodeInvalidEmail = "invalid_email"
public let SdkAuthEmailChangeErrorCodeSameEmail = "same_email"
public let SdkAuthEmailChangeErrorCodeEmailInUse = "email_in_use"
public let SdkAuthEmailChangeErrorCodeRateLimited = "rate_limited"
public let SdkAuthEmailChangeErrorCodeSendFailed = "send_failed"
public let SdkAuthEmailChangeErrorCodeNoChange = "no_change"
public let SdkAuthEmailChangeErrorCodeCodeInvalid = "code_invalid"
public let SdkAuthEmailChangeErrorCodeTooManyTries = "too_many_tries"

public class SdkAuthEmailChangeError: NSObject {
    public var code = ""
    public var message = ""
    public func endsRequest() -> Bool { code == SdkAuthEmailChangeErrorCodeNoChange }
}

public class SdkAuthEmailChangeResult: NSObject {
    public var currentEmail = ""
    public var newEmail = ""
    public var error: SdkAuthEmailChangeError?
}

public class SdkAuthEmailChangeRecheck: NSObject {
    public var outcome = ""
    public var errorKind = ""
    public var retryAfterMillis: Int64 = 0
    public var result: SdkAuthEmailChangeResult?
}

public class SdkAuthEmailChangeConfirmResult: NSObject {
    public var complete = false
    public var email = ""
    public var otherSessionsSignedOut = false
    public var error: SdkAuthEmailChangeError?
    public func needsCurrentCode() -> Bool { true }
    public func needsNewCode() -> Bool { true }
}

public class SdkAuthEmailChangeConfirmRecheck: NSObject {
    public var outcome = ""
    public var errorKind = ""
    public var retryAfterMillis: Int64 = 0
    public var result: SdkAuthEmailChangeConfirmResult?
}

public class SdkAuthEmailChangeCancelResult: NSObject {}

public class SdkNetworkUser: NSObject {
    public var email = ""
    public func emailSignIn() -> String { email }
}

public class SdkGetNetworkUserResult: NSObject {
    public var networkUser: SdkNetworkUser?
    public var error: NSError?
}

@objc public protocol SdkGetNetworkUserCallbackProtocol: NSObjectProtocol {
    func result(_ result: SdkGetNetworkUserResult?, err: Error?)
}

/// How often the network's user was read.
public var networkUserReads = 0

extension SdkApi {
    public func getNetworkUser(_ callback: SdkGetNetworkUserCallbackProtocol?) {
        networkUserReads += 1
        let result = SdkGetNetworkUserResult()
        result.networkUser = SdkNetworkUser()
        DispatchQueue.global().async { callback?.result(result, err: nil) }
    }
}

// MARK: Settings

public class SdkSeedphraseResult: NSObject {
    public var seedphrase = ""
}

public typealias SdkGenerateSeedphraseResult = SdkSeedphraseResult
public typealias SdkRegenerateSeedphraseResult = SdkSeedphraseResult

public class SdkId: NSObject {
    public var idStr = ""
}

public class SdkNetworkClientInfo: NSObject {
    public var clientId: SdkId?
    public var deviceId: SdkId?
    public var deviceName = ""
    public var deviceDescription = ""
    public var deviceSpec = ""
}

public class SdkNetworkClientInfoList: NSObject {
    public func len() -> Int { 0 }
    public func get(_ i: Int) -> SdkNetworkClientInfo? { nil }
}

public class SdkNetworkClientsResult: NSObject {
    public var clients: SdkNetworkClientInfoList?
}

public class SdkNetworkDeleteError: NSObject {
    public var message = ""
}

public class SdkNetworkDeleteResult: NSObject {
    public var deletedNetworkId = ""
    public var error: SdkNetworkDeleteError?
}

public class SdkRemoveAuthResult: NSObject {}

public let SdkSubscriptionStoreApple = "apple"
public let SdkSubscriptionStoreGoogle = "google"
public let SdkSubscriptionStoreStripe = "stripe"
public let SdkSidecarTeamErrorAdminsUnsigned = "admins_unsigned"
public let SdkSidecarTeamErrorTooFewAdmins = "too_few_admins"
public let SdkAccountDeletionStorageNone = "none"
public let SdkAccountDeletionStorageHosted = "hosted"
public let SdkAccountDeletionStorageOwnDevices = "own_devices"
public let SdkAccountDeletionCancelPageErrorNone = ""
public let SdkAccountDeletionCancelPageErrorSignInAgain = "sign_in_again"

public class SdkAccountDeletionSubscription: NSObject {
    public var store = ""
    public var periodEndTime: Int64 = 0
    public var deletionCancels = false
}

public class SdkAccountDeletionSubscriptionList: NSObject {
    public func len() -> Int { 0 }
    public func get(_ i: Int) -> SdkAccountDeletionSubscription? { nil }
}

public class SdkAccountDeletionTeam: NSObject {
    public var networkId = ""
    public var name = ""
    public var reasonId = ""
}

public class SdkAccountDeletionTeamList: NSObject {
    public func len() -> Int { 0 }
    public func get(_ i: Int) -> SdkAccountDeletionTeam? { nil }
}

public class SdkAccountDeletionSnapshot: NSObject {
    public var checking = false
    public var checkFailed = false
    public var showWarning = false
    public var subscriptions: SdkAccountDeletionSubscriptionList?
    public var storage = ""
    public var otherNetwork = false
    public var teams: SdkAccountDeletionTeamList?
    public var teamsUnread = false
}

public protocol SdkAccountDeletionListenerProtocol {
    func accountDeletionChanged(_ snapshot: SdkAccountDeletionSnapshot?)
}

public protocol SdkAccountDeletionCancelPageCallbackProtocol {
    func result(_ url: String?, errorId: String?)
}

public class SdkAccountDeletionViewController: NSObject {
    public func add(_ listener: SdkAccountDeletionListenerProtocol?) -> SdkSubProtocol? { nil }
    public func start() {}
    public func close() {}
    public func getSnapshot() -> SdkAccountDeletionSnapshot? { nil }
    public func cancelPage(_ store: String?, callback: SdkAccountDeletionCancelPageCallbackProtocol?) {}
}

// MARK: the preferences

public let SdkProductUpdatesSurfaceSettings = "settings"
public let SdkProductUpdatesEmailErrorEmpty = "empty"
public let SdkProductUpdatesEmailErrorInvalid = "invalid"
public let SdkProductUpdatesEmailErrorRateLimited = "rate_limited"
public let SdkProductUpdatesEmailErrorEmailLogin = "email_login"
public let SdkProductUpdatesEmailErrorFailed = "failed"
public func SdkProductUpdatesEmailProblem(_ email: String?) -> String { "" }

public class SdkAccountPreferencesSetArgs: NSObject {
    public var productUpdates = false
    public var productUpdatesEmail = ""
}

public func SdkNewProductUpdatesSetArgs(
    _ checked: Bool, _ email: String?, _ surface: String?, _ platform: String?, _ appVersion: String?, _ locale: String?
) -> SdkAccountPreferencesSetArgs? {
    let args = SdkAccountPreferencesSetArgs()
    args.productUpdates = checked
    args.productUpdatesEmail = checked ? (email ?? "") : ""
    return args
}

public class SdkAccountPreferencesGetResult: NSObject {
    public var productUpdates = false
    /// nil for a network that signs in with an email: the plain tick
    public var email: String?
}

public class SdkAccountPreferencesSetResult: NSObject {
    public var preferences: SdkAccountPreferencesGetResult?
}

public func SdkProductUpdatesSetResultError(_ result: SdkAccountPreferencesSetResult?) -> String { "" }

public class SdkProductUpdatesView: NSObject {
    public var checked = false
    public var showsEmail = false
    public var email = ""
    public var pendingConfirmation = false
}

public func SdkNewProductUpdatesView(_ preferences: SdkAccountPreferencesGetResult?) -> SdkProductUpdatesView? {
    let view = SdkProductUpdatesView()
    view.showsEmail = preferences?.email != nil
    view.email = preferences?.email ?? ""
    view.checked = preferences?.productUpdates == true && (!view.showsEmail || !view.email.isEmpty)
    return view
}

@objc public protocol SdkAccountPreferencesGetCallbackProtocol: NSObjectProtocol {
    func result(_ result: SdkAccountPreferencesGetResult?, err: Error?)
}

@objc public protocol SdkAccountPreferencesSetCallbackProtocol: NSObjectProtocol {
    func result(_ result: SdkAccountPreferencesSetResult?, err: Error?)
}

/// The preferences' server: what it keeps, and what becomes of its answers.
public enum PreferencesServer {
    public static var kept = SdkAccountPreferencesGetResult()
    /// a change is done although its answer is lost
    public static var takesChanges = true
    /// the kind of a change's error, "" for an answer
    public static var changeFails = ""
    public static var readFails = false
}

extension SdkApi {
    public func accountPreferencesGet(_ callback: SdkAccountPreferencesGetCallbackProtocol?) {
        DispatchQueue.global().async {
            PreferencesServer.readFails
                ? callback?.result(nil, err: NSError(domain: SdkApiErrorKindFailed, code: 1))
                : callback?.result(PreferencesServer.kept, err: nil)
        }
    }

    public func accountPreferencesUpdate(_ args: SdkAccountPreferencesSetArgs?, callback: SdkAccountPreferencesSetCallbackProtocol?) {
        if let args, PreferencesServer.takesChanges {
            let kept = SdkAccountPreferencesGetResult()
            kept.productUpdates = args.productUpdates
            kept.email = PreferencesServer.kept.email.map { args.productUpdatesEmail.isEmpty ? $0 : args.productUpdatesEmail }
            PreferencesServer.kept = kept
        }
        DispatchQueue.global().async {
            guard PreferencesServer.changeFails.isEmpty else {
                callback?.result(nil, err: NSError(domain: PreferencesServer.changeFails, code: 1))
                return
            }
            let result = SdkAccountPreferencesSetResult()
            result.preferences = PreferencesServer.kept
            callback?.result(result, err: nil)
        }
    }
}

public class SdkEarningsEmailView: NSObject {
    public var shown = false
    public var checked = false
    public var updating = false
}

public protocol SdkEarningsEmailViewListenerProtocol {
    func earningsEmailViewChanged(_ view: SdkEarningsEmailView?, errorCode: String?)
}

public class SdkAccountPreferencesViewController: NSObject {
    public func add(_ listener: SdkEarningsEmailViewListenerProtocol?) -> SdkSubProtocol? { nil }
    public func start() {}
    public func stop() {}
    public func refresh() {}
    public func getEarningsEmailView() -> SdkEarningsEmailView? { nil }
    public func getEarningsEmailError() -> String { "" }
    public func updateEarningsEmail(_ checked: Bool) {}
}

public class SdkDeviceRemote: NSObject {
    public func openAccountPreferencesViewController() -> SdkAccountPreferencesViewController? { nil }
    public func close(_ viewController: SdkAccountPreferencesViewController?) {}
}
