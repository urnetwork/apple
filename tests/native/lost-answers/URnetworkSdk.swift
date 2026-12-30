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
