import XCTest
import URnetworkSdk
@testable import URnetwork

// The add sign-in method sheet offered "Seedphrase" and sent AddAuth with no
// auth fields for it; the server answers that with "no auth method supplied",
// so the option always failed. Every method the Add button sends must name
// an auth method the server's AddAuth accepts.
//
// The sheet offered Microsoft while the api could not complete it
// (2026-12-06). It offers the login screen's single sign-on stack now
// (SsoSignInStack: Google, Apple, Microsoft and X, the ones the api lists and
// the build runs), in its order, then a wallet and an email.
final class AddAuthSheetMethodsTests: XCTestCase {

    // stacks SsoSignInStack can make, each in the stack's order
    private static let stacks: [[SsoProvider]] = [
        [],
        [.google, .apple],
        [.apple, .x],
        [.google, .apple, .microsoft],
        [.google, .apple, .microsoft, .x],
    ]

    func testEveryAddButtonRequestSuppliesAnAuthMethod() {
        for stack in Self.stacks {
            for method in addAuthSheetMethods(ssoProviders: stack) {
                guard let args = addAuthButtonArgs(method, email: "a@example.com", password: "a-long-password") else {
                    continue
                }
                XCTAssertTrue(addAuthArgsSupplyMethod(args), "\(method.rawValue): the AddAuth request supplies no auth method")
            }
        }
    }

    func testSheetOffersTheStackThenWalletAndEmail() {
        XCTAssertEqual(addAuthSheetMethods(ssoProviders: [.google, .apple, .microsoft, .x]), [.google, .apple, .microsoft, .x, .wallet, .email])
        XCTAssertEqual(addAuthSheetMethods(ssoProviders: [.apple, .x]), [.apple, .x, .wallet, .email])
        XCTAssertEqual(addAuthSheetMethods(ssoProviders: []), [.wallet, .email])
    }

    // Microsoft and X are offered only once the api lists them
    func testSheetOffersMicrosoftAndXOnlyWhenTheApiListsThem() {
        let build = SsoProvider.allCases
        // before the api answers: the sdk's default list
        XCTAssertEqual(
            addAuthSheetMethods(ssoProviders: SsoSignInStack.providers(apiMethods: nil, buildProviders: build)),
            [.google, .apple, .wallet, .email]
        )
        XCTAssertEqual(
            addAuthSheetMethods(ssoProviders: SsoSignInStack.providers(apiMethods: SsoSignInStack.stringList(["google", "apple"]), buildProviders: build)),
            [.google, .apple, .wallet, .email]
        )
        XCTAssertEqual(
            addAuthSheetMethods(ssoProviders: SsoSignInStack.providers(apiMethods: SsoSignInStack.stringList(["x", "microsoft", "apple", "google"]), buildProviders: build)),
            [.google, .apple, .microsoft, .x, .wallet, .email]
        )
        // a build without a Google flow leaves Google out
        XCTAssertEqual(
            addAuthSheetMethods(ssoProviders: SsoSignInStack.providers(
                apiMethods: SsoSignInStack.stringList(["google", "apple", "x"]),
                buildProviders: SsoSignInStack.buildProviders(googleAvailable: false, appleAvailable: true)
            )),
            [.apple, .x, .wallet, .email]
        )
    }

    func testEmailRequestCarriesTheAddressAndPassword() {
        let args = addAuthButtonArgs(.email, email: "a@example.com", password: "a-long-password")

        XCTAssertEqual(args?.userAuth, "a@example.com")
        XCTAssertEqual(args?.password, "a-long-password")
        XCTAssertNil(addAuthButtonArgs(.wallet, email: "a@example.com", password: "a-long-password"))
        // a provider adds through its own flow, never the Add button
        XCTAssertNil(addAuthButtonArgs(.x, email: "a@example.com", password: "a-long-password"))
        XCTAssertNil(addAuthButtonArgs(.microsoft, email: "a@example.com", password: "a-long-password"))
    }

    func testEveryProviderIsItsOwnMethod() {
        XCTAssertEqual(SsoProvider.allCases.map { $0.addAuthSheetMethod }, [.google, .apple, .microsoft, .x])
    }

    // the server's AddAuth branches (network_user_model.go)
    func testSupplyMatchesTheServerContract() {
        XCTAssertFalse(addAuthArgsSupplyMethod(SdkAddAuthArgs()))

        let emailOnly = SdkAddAuthArgs()
        emailOnly.userAuth = "a@example.com"
        XCTAssertFalse(addAuthArgsSupplyMethod(emailOnly))

        let jwt = SdkAddAuthArgs()
        jwt.authJwt = "token"
        XCTAssertFalse(addAuthArgsSupplyMethod(jwt))
        jwt.authJwtType = "google"
        XCTAssertTrue(addAuthArgsSupplyMethod(jwt))

        // the api's X identity token
        let xJwt = SdkAddAuthArgs()
        xJwt.authJwt = "token"
        xJwt.authJwtType = ApiBrowserSignInProvider.x.authJwtType
        XCTAssertTrue(addAuthArgsSupplyMethod(xJwt))

        let wallet = SdkAddAuthArgs()
        wallet.walletAuth = SdkWalletAuthArgs()
        XCTAssertTrue(addAuthArgsSupplyMethod(wallet))
    }
}
