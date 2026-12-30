// A synthetic URnetworkSdk with the AddAuth request and result as the sdk
// hands them to Swift through gomobile (Sdk.objc.h). It sends nothing: which
// requests reach the api is what test-add-auth-network_test.go checks.

import Foundation

/// An AddAuth request (sdk AddAuthArgs), the provider's token alone.
public final class SdkAddAuthArgs {
    public var authJwt: String = ""
    public var authJwtType: String = ""

    public init() {}
}

/// An AddAuth answer (sdk AddAuthResult).
public final class SdkAddAuthResult {
    public init() {}
}
