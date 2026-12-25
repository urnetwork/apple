import XCTest
import SwiftUI
import URnetworkSdk
@testable import URnetwork

// The single sign-on stack of the login screen and the add sign-in method
// sheet, in one order: Google, Apple, Microsoft, X. Without an answer of the
// server it is the sdk's default list of the providers the build runs, whole
// before any request. Only the login screen asks (SsoSignInMethodsModel); the
// server's answers are the sdk's, with its tests
// (sign_in_methods_view_controller_test.go). Sign in with
// X runs on the sdk's browser sign-in, as Microsoft's does. The sdk is the real
// one; the api is a fake, and nothing touches the network.
@MainActor
final class SsoSignInStackTests: XCTestCase {

    private static let apiUrl = "https://api.example"

    private static func list(_ values: [String]) -> SdkStringList? {
        SsoSignInStack.stringList(values)
    }

    private static func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    // an identity token the sdk reads the nonce of; it never checks the
    // signature (the server does)
    private static func idToken(nonce: String) -> String {
        let header = BrowserSso.base64UrlEncode(Data("{}".utf8))
        let payload = BrowserSso.base64UrlEncode(Data("{\"nonce\":\"\(nonce)\"}".utf8))
        return "\(header).\(payload).synthetic-signature"
    }

    // MARK: - the stack

    func testProvidersAreTheSdksNamesInTheStacksOrder() {
        XCTAssertEqual(SsoProvider.google.rawValue, SdkSignInMethodGoogle)
        XCTAssertEqual(SsoProvider.apple.rawValue, SdkSignInMethodApple)
        XCTAssertEqual(SsoProvider.microsoft.rawValue, SdkSignInMethodMicrosoft)
        XCTAssertEqual(SsoProvider.x.rawValue, SdkSignInMethodX)
        XCTAssertEqual(SsoProvider.allCases, [.google, .apple, .microsoft, .x])
    }

    // the sdk's default list, in the stack's order
    private static var defaultProviders: [SsoProvider] {
        var names = Set<String>()
        if let list = SdkDefaultSignInMethods() {
            for i in 0..<list.len() {
                names.insert(list.get(i))
            }
        }
        return SsoProvider.allCases.filter { names.contains($0.rawValue) }
    }

    // no api list: the sdk's default list of the build's providers
    func testTheStackIsTheSdksDefaultListOfTheBuildsProviders() {
        XCTAssertEqual(SsoSignInStack.providers(buildProviders: SsoProvider.allCases), Self.defaultProviders)
    }

    func testTheStackKeepsItsOrderWhateverTheBuildsOrder() {
        XCTAssertEqual(SsoSignInStack.providers(buildProviders: [.x, .microsoft, .apple, .google]), Self.defaultProviders)
    }

    // Microsoft and X go through the browser on every build; Google and Apple
    // need their native or browser flow
    func testABuildShowsOnlyTheProvidersItRuns() {
        XCTAssertEqual(SsoSignInStack.buildProviders(googleAvailable: true, appleAvailable: true), [.google, .apple, .microsoft, .x])
        XCTAssertEqual(SsoSignInStack.buildProviders(googleAvailable: false, appleAvailable: false), [.microsoft, .x])

        let build = SsoSignInStack.buildProviders(googleAvailable: false, appleAvailable: true)
        let stack = SsoSignInStack.providers(buildProviders: build)
        XCTAssertFalse(stack.contains(.google))
        XCTAssertEqual(stack, Self.defaultProviders.filter { build.contains($0) })
    }

    // MARK: - the buttons wait for nothing

    // the buttons are whole as the model is made, before the screen shows, and
    // stay without a network space to ask
    func testTheButtonsAreThereBeforeAnyRequest() {
        let model = SsoSignInMethodsModel(buildProviders: SsoProvider.allCases)
        let allOn = Self.defaultProviders.map { SsoSignInRow(provider: $0, off: false) }
        XCTAssertEqual(model.rows, allOn)
        model.show(networkSpace: nil)
        XCTAssertEqual(model.rows, allOn)
        model.close()
        XCTAssertEqual(model.rows, allOn)
    }

    // each service's own line, with its name and where to write
    func testAServiceThatIsOffSaysWhatToDo() {
        for (provider, name) in zip(SsoProvider.allCases, ["Google", "Apple", "Microsoft", "X"]) {
            XCTAssertEqual(provider.serviceName, name)
            XCTAssertTrue(provider.signInOffText.contains(name))
            XCTAssertTrue(provider.signInOffText.contains("support@ur.io"))
        }
    }

    func testEveryProviderHoldsItsOwnLoginAction() {
        XCTAssertEqual(SsoProvider.allCases.map { $0.loginAction }, [.google, .apple, .microsoft, .x])
        XCTAssertEqual(ApiBrowserSignInProvider.microsoft.loginAction, .microsoft)
        XCTAssertEqual(ApiBrowserSignInProvider.x.loginAction, .x)
    }

    // MARK: - Sign in with X

    func testAnXTokenSignsInAndAddsAsX() {
        XCTAssertEqual(ApiBrowserSignInProvider.x.authJwtType, SdkAuthJwtTypeX)
        XCTAssertEqual(ApiBrowserSignInProvider.microsoft.authJwtType, SdkAuthJwtTypeMicrosoft)

        let model = LoginInitialView.ViewModel(urApiService: MockUrApiService())
        let args = model.createApiBrowserAuthLoginArgs(.x, idToken: "synthetic-token")
        XCTAssertEqual(args.authJwt, "synthetic-token")
        XCTAssertEqual(args.authJwtType, "x")
    }

    func testAnXAttemptStartsOnTheApisXRoute() throws {
        let attempt = try XCTUnwrap(ApiBrowserSignIn.newAttempt(.x))
        XCTAssertEqual(attempt.provider, .x)
        XCTAssertEqual(attempt.returnScheme, "urnetwork")

        let startUrl = try XCTUnwrap(URL(string: attempt.startUrl(Self.apiUrl)))
        XCTAssertEqual(startUrl.host, "api.example")
        XCTAssertEqual(startUrl.path, "/auth/x/start")
        XCTAssertFalse((Self.query(startUrl, "state") ?? "").isEmpty)
        XCTAssertFalse((Self.query(startUrl, "nonce") ?? "").isEmpty)
    }

    func testAnXReturnSignsInWithTheApisToken() throws {
        let attempt = try XCTUnwrap(ApiBrowserSignIn.newAttempt(.x))
        let startUrl = try XCTUnwrap(URL(string: attempt.startUrl(Self.apiUrl)))
        let state = try XCTUnwrap(Self.query(startUrl, "state"))
        let nonce = try XCTUnwrap(Self.query(startUrl, "nonce"))
        let token = Self.idToken(nonce: nonce)

        let returnUrl = try XCTUnwrap(URL(string: "urnetwork://oauth/x?state=\(state)&id_token=\(token)"))
        XCTAssertEqual(ApiBrowserSignIn.finish(attempt, returnUrl: returnUrl), .signedIn(idToken: token))
    }

    func testAnXReturnThatCannotSignInSaysWhy() throws {
        let attempt = try XCTUnwrap(ApiBrowserSignIn.newAttempt(.x))
        let startUrl = try XCTUnwrap(URL(string: attempt.startUrl(Self.apiUrl)))
        let state = try XCTUnwrap(Self.query(startUrl, "state"))
        let finish = { (returnUrl: String) -> ApiBrowserSignIn.Outcome in
            ApiBrowserSignIn.finish(attempt, returnUrl: URL(string: returnUrl)!)
        }

        // the api has no X client yet: X's own words
        XCTAssertEqual(finish("urnetwork://oauth/x?state=\(state)&error=not_configured"), .failed(ApiBrowserSignIn.notConfiguredText(.x)))
        // the person backed out: nothing is shown
        XCTAssertEqual(finish("urnetwork://oauth/x?state=\(state)&error=access_denied"), .cancelled)
        XCTAssertEqual(finish("urnetwork://oauth/x?state=\(state)&error=server_error"), .failed(ApiBrowserSignIn.failedText(.x)))
        XCTAssertEqual(finish("urnetwork://oauth/x?state=\(state)"), .failed(ApiBrowserSignIn.failedText(.x)))
        // another attempt's return, or a Microsoft return, is not this attempt's
        XCTAssertEqual(finish("urnetwork://oauth/x?state=another-state&error=not_configured"), .notThisAttempt)
        XCTAssertEqual(finish("urnetwork://oauth/microsoft?state=\(state)&error=not_configured"), .notThisAttempt)
    }

    func testTheAppRoutesMicrosoftAndXReturns() throws {
        XCTAssertTrue(ApiBrowserSignIn.isReturnUrl(try XCTUnwrap(URL(string: "urnetwork://oauth/x?state=s&error=access_denied"))))
        XCTAssertTrue(ApiBrowserSignIn.isReturnUrl(try XCTUnwrap(URL(string: "urnetwork://oauth/microsoft?state=s&error=access_denied"))))
        // Google's and Apple's browser returns are BrowserSso's
        XCTAssertFalse(ApiBrowserSignIn.isReturnUrl(try XCTUnwrap(URL(string: "urnetwork://oauth/google?state=s"))))
        XCTAssertFalse(ApiBrowserSignIn.isReturnUrl(try XCTUnwrap(URL(string: "urnetwork://bittensor-sign-message?purpose=add"))))
    }

    // the direct-download build: the attempt in flight takes only its own
    // return; another provider's leaves it waiting
    func testTheBrowserAttemptTakesOnlyItsOwnReturn() throws {
        let attempts = ApiBrowserSignInAttempts()
        defer { attempts.cancel() }
        let startUrl = try XCTUnwrap(attempts.begin(.x, apiUrl: Self.apiUrl, onTimeout: {}))
        let state = try XCTUnwrap(Self.query(startUrl, "state"))
        XCTAssertTrue(attempts.isPending)

        XCTAssertNil(attempts.finish(try XCTUnwrap(URL(string: "urnetwork://oauth/microsoft?state=\(state)&error=access_denied"))))
        XCTAssertTrue(attempts.isPending)

        let finished = attempts.finish(try XCTUnwrap(URL(string: "urnetwork://oauth/x?state=\(state)&error=not_configured")))
        XCTAssertEqual(finished, ApiBrowserSignIn.Finished(provider: .x, outcome: .failed(ApiBrowserSignIn.notConfiguredText(.x))))
        XCTAssertFalse(attempts.isPending)
    }

    func testTheRouterHoldsAReturnUntilItIsTaken() throws {
        let router = DeepLinkRouter()
        let returnUrl = try XCTUnwrap(URL(string: "urnetwork://oauth/x?state=s&error=access_denied"))
        XCTAssertNil(router.consumeApiBrowserSignIn())

        router.openApiBrowserSignIn(returnUrl)
        XCTAssertEqual(router.pendingApiBrowserSignIn, returnUrl)
        XCTAssertEqual(router.consumeApiBrowserSignIn(), returnUrl)
        XCTAssertNil(router.pendingApiBrowserSignIn)
        XCTAssertNil(router.consumeApiBrowserSignIn())
    }

    // MARK: - the logos

    // four 10 by 10 squares in a 21 by 21 box, 1 apart
    func testMicrosoftLogoIsFourSquaresOneApart() {
        let rect = CGRect(x: 0, y: 0, width: 21, height: 21)
        XCTAssertEqual(MicrosoftLogoSquare(column: 0, row: 0).path(in: rect).boundingRect, CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertEqual(MicrosoftLogoSquare(column: 1, row: 0).path(in: rect).boundingRect, CGRect(x: 11, y: 0, width: 10, height: 10))
        XCTAssertEqual(MicrosoftLogoSquare(column: 0, row: 1).path(in: rect).boundingRect, CGRect(x: 0, y: 11, width: 10, height: 10))
        XCTAssertEqual(MicrosoftLogoSquare(column: 1, row: 1).path(in: rect).boundingRect, CGRect(x: 11, y: 11, width: 10, height: 10))
    }

    // X's path fills its box, with the wide stroke hollow
    func testXLogoFillsItsBoxWithTheWideStrokeHollow() {
        let path = XLogoShape().path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        XCTAssertEqual(path.boundingRect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(path.boundingRect.maxX, 24, accuracy: 0.001)
        XCTAssertEqual(path.boundingRect.minY, 1.153, accuracy: 0.001)
        XCTAssertEqual(path.boundingRect.maxY, 22.846, accuracy: 0.001)
        // the wide stroke's top, above the hollow
        XCTAssertTrue(path.contains(CGPoint(x: 2, y: 2), eoFill: true))
        // the hollow's middle
        XCTAssertFalse(path.contains(CGPoint(x: 12, y: 11.94), eoFill: true))
        // outside both strokes
        XCTAssertFalse(path.contains(CGPoint(x: 12, y: 2), eoFill: true))
    }

    // MARK: - the strings

    // Sign in with X is translated wherever Sign in with Microsoft is: the
    // Microsoft string with X in its place
    func testTheXStringsAreTheMicrosoftOnesWithX() throws {
        // …/apple/app/networkTests/SsoSignInStackTests.swift -> …/apple/app
        let appRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: appRoot.appendingPathComponent("network/Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = try XCTUnwrap(catalog?["strings"] as? [String: Any])
        let value = { (entry: [String: Any], locale: String) -> String? in
            let localizations = entry["localizations"] as? [String: Any]
            let unit = (localizations?[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }

        let pairs = [
            ("Microsoft", "X"),
            ("Sign in with Microsoft", "Sign in with X"),
            ("Sign in with Microsoft to add it as a sign-in method.", "Sign in with X to add it as a sign-in method."),
            ("Sign in with Microsoft isn't available yet. Try another way to sign in.", "Sign in with X isn't available yet. Try another way to sign in."),
            ("Error signing in with Microsoft", "Error signing in with X"),
            ("Microsoft sign-in method added", "X sign-in method added"),
        ]
        for (microsoftKey, xKey) in pairs {
            let microsoft = try XCTUnwrap(strings[microsoftKey] as? [String: Any], microsoftKey)
            let x = try XCTUnwrap(strings[xKey] as? [String: Any], xKey)
            let microsoftLocalizations = try XCTUnwrap(microsoft["localizations"] as? [String: Any], microsoftKey)
            let xLocalizations = try XCTUnwrap(x["localizations"] as? [String: Any], xKey)
            XCTAssertEqual(Set(xLocalizations.keys), Set(microsoftLocalizations.keys), xKey)
            for locale in microsoftLocalizations.keys {
                XCTAssertEqual(value(x, locale), value(microsoft, locale)?.replacingOccurrences(of: "Microsoft", with: "X"), "\(xKey) in \(locale)")
            }
        }
    }
}
