import XCTest
import URnetworkSdk
@testable import URnetwork

// A refused sign-in showed the app's generic line ("Error signing in with X",
// "There was an error logging in") where the api said why in a sentence, such
// as X's refusal of an account without a confirmed email, which says what to
// do (owner 2026-12-06, Question 90). Every sign-in screen now shows the
// server's words, and its generic line only for a refusal without words a
// person can read: a bare code or nothing. The refusals with a code of their
// own keep their lines. The sdk is the real one; nothing touches the network.
final class SignInRefusalTests: XCTestCase {

    private static let noEmail = "Your X account has no confirmed email address. Add one in X's settings and try again, or sign in another way."
    private static let signInLine = String(localized: "There was an error logging in")
    private static let createLine = "There was an error creating your network. Please try again."

    private static func loginError(_ message: String, code: String = "") -> SdkAuthLoginResultError {
        let resultError = SdkAuthLoginResultError()
        resultError.code = code
        resultError.message = message
        return resultError
    }

    private static func addError(_ message: String) -> SdkAddAuthError {
        let resultError = SdkAddAuthError()
        resultError.message = message
        return resultError
    }

    // the api's X return for `attempt` with its `error`
    private static func xReturn(_ attempt: ApiBrowserSignInAttempt, error: String) throws -> URL {
        let startUrl = try XCTUnwrap(URL(string: attempt.startUrl("https://api.example")))
        let state = try XCTUnwrap(URLComponents(url: startUrl, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
        let query = BrowserSso.encodeQuery([("state", state), ("error", error)])
        return try XCTUnwrap(URL(string: "urnetwork://oauth/x?\(query)"))
    }

    // MARK: - browser returns

    // the root cause: X's sentence showed as "Error signing in with X"
    func testXsNoEmailRefusalShowsItsWords() throws {
        let attempt = try XCTUnwrap(ApiBrowserSignIn.newAttempt(.x))
        let returnUrl = try Self.xReturn(attempt, error: Self.noEmail)
        XCTAssertEqual(ApiBrowserSignIn.finish(attempt, returnUrl: returnUrl), .failed(Self.noEmail))
    }

    func testAnXRefusalByCodeShowsTheGenericLine() throws {
        for code in ["invalid_request", "server_error"] {
            let attempt = try XCTUnwrap(ApiBrowserSignIn.newAttempt(.x))
            let returnUrl = try Self.xReturn(attempt, error: code)
            XCTAssertEqual(ApiBrowserSignIn.finish(attempt, returnUrl: returnUrl), .failed(ApiBrowserSignIn.failedText(.x)), code)
        }
    }

    // Google and Apple through the browser (the direct-download build)
    func testAGoogleOrAppleRefusalShowsItsWordsAndACodeTheGenericLine() {
        let words = "Could not verify your sign in. Please try again."
        XCTAssertEqual(BrowserSso.Failure.provider(words).userMessage, words)
        XCTAssertEqual(BrowserSso.Failure.provider("user_cancelled_authorize").userMessage, Self.signInLine)
        XCTAssertEqual(BrowserSso.Failure.provider("").userMessage, Self.signInLine)
    }

    // MARK: - the sign-in screen (AuthLoginResult error)

    func testASignInRefusalShowsTheServersWords() {
        let refusal = UrApiService.authLoginRefusal(Self.loginError(Self.noEmail))
        XCTAssertEqual(refusal as? SignInRefusedError, SignInRefusedError(message: Self.noEmail))
        XCTAssertEqual(signInFailureText(refusal), Self.noEmail)
        // a status in front is not part of the words
        let status = UrApiService.authLoginRefusal(Self.loginError("401 Could not verify your sign in. Please try again."))
        XCTAssertEqual(signInFailureText(status), "Could not verify your sign in. Please try again.")
    }

    func testASignInRefusalWithoutWordsShowsTheGenericLine() {
        for message in ["invalid_request", "", "  "] {
            XCTAssertEqual(signInFailureText(UrApiService.authLoginRefusal(Self.loginError(message))), Self.signInLine, message)
        }
        // a request that failed is not a refusal
        XCTAssertEqual(signInFailureText(URLError(.notConnectedToInternet)), Self.signInLine)
    }

    // the refusals with a code of their own keep their lines
    func testCodedRefusalsKeepTheirLines() {
        let sessionLimit = UrApiService.authLoginRefusal(Self.loginError(Self.noEmail, code: SdkSessionErrorCodeLimitReached))
        XCTAssertEqual(signInFailureText(sessionLimit), SessionLimitReachedError.message)

        let mismatch = UrApiService.authLoginRefusal(Self.loginError(Self.noEmail, code: BittensorWallet.signatureMismatchCode))
        XCTAssertTrue(mismatch is WalletSignatureMismatchError)
        XCTAssertNil(SignInRefusedError.text(for: mismatch))
        XCTAssertEqual(signInFailureText(mismatch, failureMessage: "a wallet's own words"), "a wallet's own words")
    }

    // MARK: - Add sign-in method (AddAuthResult error)

    func testAnAddRefusalShowsTheServersWordsOrTheProvidersLine() {
        let xLine = ApiBrowserSignIn.failedText(.x)
        XCTAssertEqual(addAuthFailureText(UrApiService.addAuthRefusal(Self.addError(Self.noEmail)), generic: xLine), Self.noEmail)
        XCTAssertEqual(addAuthFailureText(UrApiService.addAuthRefusal(Self.addError("invalid_request")), generic: xLine), xLine)
        XCTAssertEqual(addAuthFailureText(UrApiService.addAuthRefusal(Self.addError("")), generic: Self.signInLine), Self.signInLine)
    }

    // a request that failed is worded by the sdk's kind of its error, never
    // its own text (owner decision 5); a wallet's mismatch keeps its words
    func testAnAddFailureThatIsNotARefusalIsWordedByItsKind() {
        let failed = NSError(domain: "synthetic", code: 1, userInfo: [NSLocalizedDescriptionKey: "The request failed."])
        XCTAssertEqual(addAuthFailureText(failed, generic: Self.signInLine), "We couldn't add the sign-in method. Try again.")
        let mismatch = WalletSignatureMismatchError(message: "This signature isn't from the address you entered.")
        XCTAssertEqual(addAuthFailureText(mismatch, generic: Self.signInLine), "This signature isn't from the address you entered.")
    }

    // MARK: - the sign-up (NetworkCreateResult error)

    func testASignUpRefusalShowsTheServersWords() throws {
        let refused = SdkNetworkCreateResult()
        let resultError = SdkNetworkCreateResultError()
        resultError.message = Self.noEmail
        refused.error = resultError
        let refusal = try XCTUnwrap(UrApiService.createNetworkRefusal(refused))
        XCTAssertEqual(createNetworkFailureMessage(refusal), Self.noEmail)
        XCTAssertEqual(createNetworkFailureMessage(NetworkCreateError.refused(message: "401 Network name not available")), "Network name not available")
    }

    // The account is there and this device isn't signed in to it: no line says
    // that making the account failed.
    func testADeviceThatDidNotSignInToANewAccountSaysThatItIsThere() {
        let failure = NSError(domain: "test", code: 1)
        let signIn = deviceSignInFailureText(failure, newNetwork: true)
        let again = deviceSignInFailureText(failure, newNetwork: true, triesAgain: true)
        XCTAssertEqual(signIn, String(localized: "Your account may already have been created. Sign in to continue."))
        XCTAssertEqual(again, String(localized: "Your account was created, but this device couldn't finish signing in. Try again."))
        XCTAssertEqual(deviceSignInFailureText(failure, newNetwork: false), Self.signInLine)
    }

    func testASignUpRefusalByCodeShowsTheGenericLine() {
        XCTAssertEqual(createNetworkFailureMessage(NetworkCreateError.refused(message: "invalid_request")), Self.createLine)
        XCTAssertEqual(createNetworkFailureMessage(NetworkCreateError.refused(message: " ")), Self.createLine)
    }
}
