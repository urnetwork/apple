import XCTest
import URnetworkSdk
@testable import URnetwork

// The add sign-in method sheet offered "Seedphrase" and sent AddAuth with no
// auth fields for it; the server answers that with "no auth method supplied",
// so the option always failed. Every method the Add button sends must name
// an auth method the server's AddAuth accepts.
//
// The sheet offers the login screen's single sign-on stack (SsoSignInStack:
// Google, Apple, Microsoft and X, the ones the sdk's default list names and
// the build runs), in its order, then a wallet and an email; it asks the api
// nothing when it opens.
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

    // the sdk's default list of the build's providers, then a wallet and an
    // email
    func testSheetOffersTheBuildsStack() {
        let stack = SsoSignInStack.providers(buildProviders: SsoProvider.allCases)
        XCTAssertEqual(addAuthSheetMethods(ssoProviders: stack), stack.map { $0.addAuthSheetMethod } + [.wallet, .email])
        // a build without a Google flow leaves Google out
        let noGoogle = SsoSignInStack.providers(buildProviders: SsoSignInStack.buildProviders(googleAvailable: false, appleAvailable: true))
        XCTAssertFalse(addAuthSheetMethods(ssoProviders: noGoogle).contains(.google))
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
