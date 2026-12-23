import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * Every token refresh signs the jwt without `guest_mode`, so after one refresh
 * a legacy guest network (no login method) no longer carries the claim. The
 * server reports it on the subscription balance (`guest`). A refreshed guest
 * must still be a guest. A server that takes a guest's payment says so
 * (`guest_can_pay`): the guest pays first and adds a sign-in after (owner,
 * 2026-12-22). An older one refuses it, so there a guest must reach the
 * in-place conversion, not the checkout.
 *
 * Until the balance answers, a refreshed guest reads as an account. The
 * checkout does not wait for the answer: a guest that bought from the App
 * Store, which the server cannot refuse, adds its sign-in method right after
 * the payment (support inbox 7334: an App Store year bought on the guest
 * network the app was in).
 */
struct GuestPurchaseGateTests {

    /// The entry once the guest status is known, on a server that refuses a
    /// guest's payment.
    private static func knownEntry(isGuest: Bool, signInMethodAdded: Bool = false) -> GuestAccount.PurchaseEntry {
        GuestAccount.purchaseEntry(isGuest: isGuest, guestCanPay: false, signInMethodAdded: signInMethodAdded)
    }

    /// Where the server takes a guest's payment, the checkout opens for a guest.
    @Test func aGuestWhoCanPayReachesTheCheckout() {
        #expect(GuestAccount.purchaseEntry(isGuest: true, guestCanPay: true) == .checkout)
        #expect(GuestAccount.purchaseEntry(isGuest: true, guestCanPay: false) == .addSignInMethod)
        #expect(GuestAccount.purchaseEntry(isGuest: false, guestCanPay: false) == .checkout)
    }

    /// The balance says whether it does, and a refusal takes it back.
    @MainActor
    @Test func theBalanceSaysWhetherAGuestCanPay() async {
        let balance = SdkSubscriptionBalanceResult()
        balance.guest = true
        let viewModel = SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(read: { _ in balance })
        )
        #expect(!viewModel.guestCanPay)
        await viewModel.fetchSubscriptionBalance()
        #expect(viewModel.isGuest)
        #expect(!viewModel.guestCanPay, "an older server says nothing")
        balance.guestCanPay = true
        await viewModel.fetchSubscriptionBalance()
        #expect(viewModel.guestCanPay)
        viewModel.serverRefusedGuestPurchase()
        #expect(!viewModel.guestCanPay)
        #expect(viewModel.isGuest)
    }

    /// Every way in passes the server's answer on.
    @Test func theGatesReadTheServersAnswer() throws {
        let gate = try Self.source("network/Main/Account/GuestPurchaseGate.swift")
        #expect(gate.components(separatedBy: "guestCanPay: subscriptionBalanceViewModel.guestCanPay").count == 3)
        let intro = try Self.source("network/Shared/Views/Introduction/IntroductionView.swift")
        #expect(intro.contains("guestCanPay: subscriptionBalanceViewModel.guestCanPay"))
    }

    @Test func aRefreshedLegacyGuestIsAGuest() {
        #expect(GuestAccount.isGuest(guestModeClaim: false, serverGuest: true))
        #expect(GuestAccount.isGuest(guestModeClaim: nil, serverGuest: true))
    }

    @Test func aRefreshedLegacyGuestDoesNotReachCheckout() {
        let isGuest = GuestAccount.isGuest(guestModeClaim: false, serverGuest: true)
        #expect(Self.knownEntry(isGuest: isGuest) == .addSignInMethod)
    }

    @Test func anAccountReachesCheckout() {
        let isGuest = GuestAccount.isGuest(guestModeClaim: false, serverGuest: false)
        #expect(Self.knownEntry(isGuest: isGuest) == .checkout)
    }

    /**
     * The conversion is opened from the purchase the guest was starting. Once
     * it added a sign-in method, closing it continues to that checkout at once
     * (the re-signed jwt and the refetched balance are still in flight, so the
     * guest signals still read true); it used to close the purchase with it,
     * and the user had to open the upgrade again.
     */
    @Test func aConvertedGuestContinuesToTheCheckout() {
        let isGuest = GuestAccount.isGuest(guestModeClaim: false, serverGuest: true)
        #expect(Self.knownEntry(isGuest: isGuest, signInMethodAdded: true) == .checkout)
        #expect(GuestAccount.conversionClosed(signInMethodAdded: true) == .continueToCheckout)
    }

    /// A cancelled conversion is not a way into the checkout.
    @Test func aCancelledConversionClosesThePurchase() {
        let isGuest = GuestAccount.isGuest(guestModeClaim: false, serverGuest: true)
        #expect(Self.knownEntry(isGuest: isGuest, signInMethodAdded: false) == .addSignInMethod)
        #expect(GuestAccount.conversionClosed(signInMethodAdded: false) == .closePurchase)
    }

    // MARK: an unknown guest status

    /// Before the balance answers, or after the read failed, the plans show
    /// and sell: they used to hide behind a spinner, and a failed read kept
    /// them away.
    @Test func anUnknownGuestStatusReachesTheCheckout() throws {
        let isGuest = GuestAccount.isGuest(guestModeClaim: false, serverGuest: false)
        #expect(GuestAccount.purchaseEntry(isGuest: isGuest, guestCanPay: false) == .checkout)

        let gate = try Self.source("network/Main/Account/GuestPurchaseGate.swift")
        // the gate itself: the conversion it opens does read the account
        let wrapper = try #require(gate.range(of: "struct GuestPurchaseGate"))
        for wait in ["isGuestKnown", "ProgressView()", "SectionLoadFailedView("] {
            #expect(!gate[wrapper.lowerBound...].contains(wait), "the gate waits: \(wait)")
        }
        #expect(!(try Self.source("network/Shared/Views/Introduction/IntroductionView.swift")).contains("isGuestKnown"))
    }

    /// A guest goes to the conversion, a sign-in method added from the entry
    /// continues to the checkout, and an answer that arrives while the App
    /// Store takes the payment leaves its screen.
    @Test func anAnswerDuringAPurchaseDoesNotTakeTheCheckoutAway() {
        #expect(GuestAccount.purchaseEntry(isGuest: true, guestCanPay: false) == .addSignInMethod)
        #expect(GuestAccount.purchaseEntry(isGuest: true, guestCanPay: false, signInMethodAdded: true) == .checkout)
        #expect(GuestAccount.purchaseEntry(isGuest: true, guestCanPay: false, purchaseUnderway: true) == .checkout)
    }

    /// The paid screen of a guest asks for the sign-in method, whichever is
    /// known first; on the upgrade and offer sheets (the gate) and the intro.
    @Test func aGuestThatBoughtAddsItsSignInMethodAfterwards() throws {
        #expect(GuestAccount.asksForSignIn(purchased: true, isGuest: true, guestCanPay: false))
        #expect(!GuestAccount.asksForSignIn(purchased: true, isGuest: false, guestCanPay: false))
        #expect(!GuestAccount.asksForSignIn(purchased: false, isGuest: true, guestCanPay: false))
        // the sdk asks where the server takes the payment, so not twice
        #expect(!GuestAccount.asksForSignIn(purchased: true, isGuest: true, guestCanPay: true))

        let gate = try Self.source("network/Main/Account/GuestPurchaseGate.swift")
        #expect(gate.contains(".modifier(GuestSignInAfterPurchase("))
        #expect(gate.contains("purchaseUnderway: subscriptionManager.isPurchasing || subscriptionManager.purchaseSuccess"))
        let intro = try Self.source("network/Shared/Views/Introduction/IntroductionView.swift")
        let paid = try #require(intro.range(of: "PurchaseSuccessView("))
        let next = try #require(intro.range(of: "} else if showsCryptoInvoice {", range: paid.upperBound..<intro.endIndex))
        #expect(intro[paid.upperBound..<next.lowerBound].contains(".modifier(GuestSignInAfterPurchase(urApiService: api))"))
    }

    // MARK: every upgrade sheet is gated

    // …/apple/app/networkTests/GuestPurchaseGateTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The Account screen's upgrade sheet had no gate: only its Get Pro
    /// button hid for a known guest, so a refreshed guest opened the App
    /// Store purchase there, and the direct download's crypto entries and a
    /// guest refusal reached the plans. Every sheet that sells Pro presents
    /// the upgrade inside GuestPurchaseGate.
    @Test func everyUpgradeSheetIsInsideTheGate() throws {
        let paths = [
            "network/Main/Account/AccountRootView.swift",
            "network/Main/Connect/ConnectView-iOS.swift",
            "network/Main/Connect/ConnectView-macOS.swift",
        ]
        for path in paths {
            let source = try Self.source(path)
            var searchStart = source.startIndex
            var sheets = 0
            while let upgrade = source.range(of: "UpgradeSubscriptionSheet(", range: searchStart..<source.endIndex) {
                let presented = try #require(
                    source.range(of: ".sheetOffTheFold(", options: .backwards, range: source.startIndex..<upgrade.lowerBound),
                    "\(path): an upgrade sheet outside a sheet"
                )
                #expect(
                    source[presented.upperBound..<upgrade.lowerBound].contains("GuestPurchaseGate("),
                    "\(path): an upgrade sheet outside the gate"
                )
                sheets += 1
                searchStart = upgrade.upperBound
            }
            #expect(0 < sheets, "\(path) presents no upgrade sheet")
        }
    }
}
