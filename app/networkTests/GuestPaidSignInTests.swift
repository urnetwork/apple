//
//  GuestPaidSignInTests.swift
//  networkTests
//
//  A guest that has paid (owner, 2026-12-22: "Pay first, sign-in after"): it
//  is asked to add a sign-in while the sdk says so, it can put that off, an
//  address whose code was never entered goes on with its code, and a sign out
//  asks first. The sdk decides when (its own tests hold the rule).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
private final class GuestSubscriptionState: SubscriptionStateTracking {
    var onChange: (() -> Void)?
    var state = SubscriptionState()
    var asksBeforeSignOut = false
    private(set) var putOffCount = 0

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {}
    func refresh() {}
    func closeOtherPlanNotice() {}
    func buyProOffer(shownPlan: String) -> BuyProOffer? { nil }
    func canBuyPro() -> Bool { true }
    func planNote(yearly: Bool, card: Bool) -> String { "" }

    func putOffGuestSignIn() {
        putOffCount += 1
        state.guestSignIn = ""
        onChange?()
    }

    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String {
        user?.userAuth ?? ""
    }

    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan {
        .unchanged
    }
}

private final class NetworkUserApi: MockUrApiService {
    var userAuth: String?
    private(set) var readCount = 0

    override func networkUser() async throws -> SdkNetworkUser {
        readCount += 1
        guard let userAuth else {
            throw URLError(.notConnectedToInternet)
        }
        let user = SdkNetworkUser()
        user.userAuth = userAuth
        return user
    }
}

@MainActor
struct GuestPaidSignInTests {

    // …/apple/app/networkTests/GuestPaidSignInTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: network.appendingPathComponent(path), encoding: .utf8)
    }

    private static func viewModel(
        _ tracker: SubscriptionStateTracking,
        api: MockUrApiService = MockUrApiService(),
        balance: SdkSubscriptionBalanceResult? = nil
    ) -> SubscriptionBalanceViewModel {
        SubscriptionBalanceViewModel(
            urApiService: api,
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(read: { _ in balance }),
            subscriptionState: tracker
        )
    }

    // MARK: the request

    @Test func itIsAskedOnlyAfterAPaymentAndUntilItIsPutOff() {
        let tracker = GuestSubscriptionState()
        let viewModel = Self.viewModel(tracker)
        #expect(!viewModel.guestSignInAsked)
        tracker.state.guestSignIn = SdkGuestSignInBeforePayment
        tracker.onChange?()
        #expect(!viewModel.guestSignInAsked)
        tracker.state.guestSignIn = SdkGuestSignInAfterPayment
        tracker.onChange?()
        #expect(viewModel.guestSignInAsked)
        viewModel.putOffGuestSignIn()
        #expect(tracker.putOffCount == 1)
        #expect(!viewModel.guestSignInAsked)
    }

    // MARK: the code of an address added before

    @Test func anAddressWithoutItsCodeGoesOnWithItsCode() async {
        let tracker = GuestSubscriptionState()
        let api = NetworkUserApi()
        api.userAuth = "a@example.com"
        let viewModel = Self.viewModel(tracker, api: api)
        // nothing paid for: the account is not read
        #expect(await viewModel.guestSignInCodeUserAuth() == "")
        #expect(api.readCount == 0)

        tracker.asksBeforeSignOut = true
        #expect(await viewModel.guestSignInCodeUserAuth() == "a@example.com")
        #expect(api.readCount == 1)

        // not readable: the sign-in methods show
        api.userAuth = nil
        #expect(await viewModel.guestSignInCodeUserAuth() == "")
    }

    @Test func aGuestWithNoAddressIsNotReadForOne() async {
        let tracker = GuestSubscriptionState()
        tracker.asksBeforeSignOut = true
        let api = NetworkUserApi()
        api.userAuth = "a@example.com"
        let balance = SdkSubscriptionBalanceResult()
        balance.guest = true
        let viewModel = Self.viewModel(tracker, api: api, balance: balance)
        await viewModel.fetchSubscriptionBalance()
        #expect(await viewModel.guestSignInCodeUserAuth() == "")
        #expect(api.readCount == 0)
    }

    // MARK: the sign out

    @Test func aSignOutAsksOnlyForTheNetworkThatPaid() {
        let gate = GuestPaidSignOut()
        var ran = 0
        gate.request(networkId: "network-1") { ran += 1 }
        #expect(ran == 1)
        #expect(gate.pending == nil)

        gate.read(networkId: "network-1", asks: true)
        gate.request(networkId: "network-1") { ran += 1 }
        #expect(ran == 1)
        #expect(gate.pending != nil)
        // closed: still signed in
        gate.cancel()
        #expect(ran == 1)
        #expect(gate.pending == nil)

        gate.request(networkId: "network-1") { ran += 1 }
        gate.confirm()
        gate.confirm()
        #expect(ran == 2)

        // another account, and no account
        gate.request(networkId: "network-2") { ran += 1 }
        gate.request(networkId: nil) { ran += 1 }
        #expect(ran == 4)
        // another account's answer leaves this one's
        gate.read(networkId: "network-2", asks: false)
        gate.request(networkId: "network-1") { ran += 1 }
        #expect(ran == 4)
        gate.cancel()
        // a sign-in was added
        gate.read(networkId: "network-1", asks: false)
        gate.request(networkId: "network-1") { ran += 1 }
        #expect(ran == 5)
    }

    /// Who stays is told so once: a switch between networks waits for it.
    @Test func whoStaysIsToldOnce() {
        let gate = GuestPaidSignOut()
        var left = 0, stayed = 0
        func leave() { gate.request(networkId: "network-1", signOut: { left += 1 }, stays: { stayed += 1 }) }
        leave()
        #expect((left, stayed) == (1, 0))
        gate.read(networkId: "network-1", asks: true)
        leave()
        gate.cancel()
        gate.cancel()
        #expect((left, stayed) == (1, 1))
        // the alert closes after its answer
        leave()
        gate.confirm()
        gate.cancel()
        #expect((left, stayed) == (2, 1))
    }

    @Test func theGateHearsTheSdksAnswer() {
        let tracker = GuestSubscriptionState()
        tracker.asksBeforeSignOut = true
        let viewModel = Self.viewModel(tracker)
        var answers: [Bool] = []
        viewModel.onAsksBeforeSignOut = { answers.append($0) }
        // no balance yet: a new window doesn't take back what another read
        tracker.onChange?()
        #expect(answers.isEmpty)
        viewModel.applySubscriptionState(SdkSubscriptionBalanceResult())
        #expect(answers == [true])
        tracker.asksBeforeSignOut = false
        tracker.onChange?()
        #expect(answers == [true, false])
    }

    // MARK: the wiring

    /// Every sign out the user asks for goes through the question; an account
    /// that was deleted, or a session another device ended, does not.
    @Test func everySignOutTheUserAsksForAsksFirst() throws {
        for path in ["ContentView.swift", "NetworkApp.swift"] {
            let source = try Self.source(path)
            #expect(source.components(separatedBy: "GuestPaidSignOut.shared.request(").count == 2, "\(path)")
            let question = try #require(source.range(of: "GuestPaidSignOut.shared.request("), "\(path)")
            let keyWarning = try #require(source.range(of: "BittensorKeySignOut.shared.request("), "\(path)")
            #expect(question.upperBound < keyWarning.lowerBound, "\(path) warns about the key first")
        }
        let sessions = try Self.source("Main/Account/Sessions/SessionsView.swift")
        // this app's own session leaves by ContentView's one way out, which asks
        #expect(sessions.components(separatedBy: "store.confirm(confirmation)").count == 2)
        #expect(sessions.contains("store.confirm(confirmation) { signOutHere?(isKeyWarned: keyNeedsBackup) }"))
        #expect(!sessions.contains("GuestPaidSignOut"))
        #expect(try Self.source("ContentView.swift").contains("SignOutHereAction { signOut(.signOut, isKeyWarned: $0) }"))
        #expect(!(try Self.source("Main/Account/Settings/SettingsView.swift")).contains("GuestPaidSignOut"))

        let main = try Self.source("Main/MainView.swift")
        let presenter = try #require(main.range(of: ".modifier(GuestPaidSignInPresenter("))
        let balance = try #require(main.range(of: ".environmentObject(subscriptionBalanceViewModel)"))
        #expect(presenter.upperBound < balance.lowerBound, "the request has no balance to read")
        #expect(main.contains("balance.onAsksBeforeSignOut = "))
    }

    /// The request opens on the code of an address added before.
    @Test func theConversionOpensOnTheCode() throws {
        let gate = try Self.source("Main/Account/GuestPurchaseGate.swift")
        #expect(gate.contains("codeUserAuth = await subscriptionBalanceViewModel.guestSignInCodeUserAuth()"))
        #expect(gate.contains("codeUserAuth: codeUserAuth,"))
        let sheet = try Self.source("Main/Account/Settings/AddAuthSheet.swift")
        #expect(sheet.contains("AddedSignInVerifyModel(api: api, codeUserAuth: codeUserAuth)"))
        #expect(sheet.contains("await verifyModel.sendFirstCode()"))
    }

    // MARK: the copy

    @Test func theCopyIsTranslatedIntoEveryLanguage() throws {
        let copy = [
            "Add a sign-in method",
            "What you paid for is tied to this device. Add a sign-in method so you don't lose it if you lose the device.",
            "Not now",
            "Sign out and lose what you paid for?",
            "You can't sign back in to this network yet, so you would lose what you paid for. Add a sign-in method first.",
            "Sign out anyway",
        ]
        let presenter = try Self.source("Main/Account/GuestPaidSignIn.swift")
        for words in copy {
            #expect(presenter.contains("\"\(words)\""), "\(words)")
        }
        try CatalogCopy.expectTranslated(copy)
    }
}
