//
//  ProSaleGateTests.swift
//  networkTests
//
//  A Team has a plan of its own in place of Pro, and the App Store takes the
//  money before the server hears of a purchase. So nothing opens one of its
//  sheets for Pro but right after the sdk's CanBuyPro said yes. StoreKit's
//  sheets can't be opened in a test: the sources are read for that part.
//

import Combine
import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct ProSaleGateTests {

    // …/apple/app/networkTests/ProSaleGateTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    private static let manager = "Shared/ViewModels/AppStoreSubscriptionManager.swift"
    private static let computeStore = "Main/Sidecar/ComputePlans/ComputeAppStore.swift"
    private static let question = "guard maySellPro() else {"

    /// Everything of StoreKit that takes money.
    private static let sheets = [
        ".purchase(options:", ".purchase(confirmIn:", "presentOfferCodeRedeemSheet(", "offerCodeRedemption(",
        "presentCodeRedemptionSheet(", "SubscriptionStoreView(", "StoreView(", "ProductView(", "PurchaseIntent",
        "SKPaymentQueue", "environment(\\.purchase)", "offer-codes/redeem", "apps.apple.com/redeem",
    ]

    /// The sources without their comments, by their paths under `network`.
    private static func sources() throws -> [String: String] {
        let root = network.standardizedFileURL.path
        var sources: [String: String] = [:]
        let files = try #require(FileManager.default.enumerator(atPath: root))
        for case let path as String in files where path.hasSuffix(".swift") {
            sources[path] = code(try String(contentsOfFile: root + "/" + path, encoding: .utf8))
        }
        return sources
    }

    private static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let line = line.trimmingCharacters(in: .whitespaces)
                return !line.hasPrefix("//") && !line.hasPrefix("*") && !line.hasPrefix("/*")
            }
            .joined(separator: "\n")
    }

    private static func count(_ words: String, in code: String) -> Int {
        code.components(separatedBy: words).count - 1
    }

    // MARK: no way round it

    /// One file opens them for Pro. The compute plans' store opens one too:
    /// that sells a compute plan or the Team's own.
    @Test func proIsSoldInOneFile() throws {
        var found: [String: [String: Int]] = [:]
        for (path, code) in try Self.sources() {
            for sheet in Self.sheets where code.contains(sheet) {
                found[path, default: [:]][sheet] = Self.count(sheet, in: code)
            }
        }
        #expect(found == [
            Self.manager: [".purchase(options:": 1, "presentOfferCodeRedeemSheet(": 2],
            Self.computeStore: [".purchase(options:": 1],
        ])
        #expect(try Self.sources()[Self.computeStore]?.contains("supporter") == false)
    }

    /// The question comes last: what it said still holds as the sheet opens.
    @Test func nothingWaitsBetweenTheQuestionAndTheSheet() throws {
        let code = try #require(try Self.sources()[Self.manager])
        #expect(Self.count(Self.question, in: code) == 2)
        #expect(Self.count("presentRedeemSheet(", in: code) == 2, "its declaration and one caller")
        for opening in ["try await product.purchase(options:", "try await Self.presentRedeemSheet()"] {
            let sheet = try #require(code.range(of: opening), "\(opening) is gone")
            let asked = try #require(
                code.range(of: Self.question, options: .backwards, range: code.startIndex..<sheet.lowerBound),
                "\(opening) without the question"
            )
            let between = code[asked.upperBound..<sheet.lowerBound]
            // a no goes no further
            let end = try #require(between.range(of: "\n                return\n            }\n")
                ?? between.range(of: "\n            return\n        }\n"))
            let rest = between[end.upperBound...]
            for wait in ["await", "Task", "func ", "async"] {
                #expect(!rest.contains(wait), "\(wait) between the question and \(opening)")
            }
        }
        // inside it, only the sheet itself waits
        let present = try #require(code.range(of: "private static func presentRedeemSheet()"))
        let body = code[present.upperBound...].components(separatedBy: "\n    }\n")[0]
        #expect(Self.count("await ", in: body) == 2)
        #expect(Self.count("await AppStore.presentOfferCodeRedeemSheet(", in: body) == 2)
    }

    /// The sdk's own answer, and the page of the Team's plan.
    @Test func theAppAsksTheSdk() throws {
        let sources = try Self.sources()
        let main = try #require(sources["Main/MainView.swift"])
        #expect(main.contains("proSaleGate.canBuyPro = { [weak balance] in balance?.canBuyPro() ?? false }"))
        #expect(main.contains("deepLinkRouter.open(.place(.account([.sidecar(.team(.plan))])))"))
        #expect(sources["Shared/Billing/SubscriptionState.swift"]?.contains("tracker?.canBuyPro() ?? false") == true)
        // whatever sells Pro over the pages gives way to that page
        for path in [
            "Main/Account/AccountRootView.swift", "Main/Connect/ConnectView-iOS.swift",
            "Main/Connect/ConnectView-macOS.swift", "Shared/Views/Introduction/IntroductionView.swift",
            "Shared/Views/Introduction/OnboardingOfferSheet.swift",
        ] {
            #expect(sources[path]?.contains(".closesForTeamPlan(subscriptionManager.proSaleGate") == true, "\(path)")
        }
    }

    // MARK: the answer

    @Test func theAnswerIsAskedAnewEachTime() {
        let tracker = SellingState()
        let viewModel = SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(),
            subscriptionState: tracker
        )
        #expect(viewModel.canBuyPro())
        tracker.sellsPro = false
        #expect(!viewModel.canBuyPro())
    }

    @Test func aTeamsPlanOpensInPlaceOfPro() {
        let gate = ProSaleGate()
        var opened = 0
        var closed = 0
        gate.openTeamPlan = { opened += 1; return true }
        let sub = gate.gaveWay.sink { closed += 1 }
        defer { sub.cancel() }

        gate.canBuyPro = { true }
        #expect(gate.ask() == .sells)
        #expect(opened == 0 && closed == 0)

        gate.canBuyPro = { false }
        #expect(gate.ask() == .teamPlan)
        #expect(opened == 1 && closed == 1)
    }

    /// Nobody told it, or the app has no page for the Team's plan: nothing is
    /// sold, and what sells Pro stays and says so.
    @Test func withoutAnAnswerNothingIsSold() {
        let gate = ProSaleGate()
        var closed = 0
        let sub = gate.gaveWay.sink { closed += 1 }
        defer { sub.cancel() }
        #expect(gate.ask() == .notReady)
        #expect(closed == 0)
    }

    #if !DIRECT_DOWNLOAD
    @Test func theAppStoreSaysWhyOnlyWhereNoPageOpens() {
        let manager = AppStoreSubscriptionManager(networkId: nil)
        #expect(!manager.maySellPro())
        #expect(manager.purchaseError != nil)
        manager.resetPurchaseState()

        manager.proSaleGate.openTeamPlan = { true }
        #expect(!manager.maySellPro())
        #expect(manager.purchaseError == nil)

        manager.proSaleGate.canBuyPro = { true }
        #expect(manager.maySellPro())
        #expect(!manager.isPurchasing)
    }
    #endif
}

/// Sells Pro or not, as it is told.
@MainActor
private final class SellingState: SubscriptionStateTracking {
    var sellsPro = true

    var onChange: (() -> Void)?
    let state = SubscriptionState()
    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {}
    func refresh() {}
    func closeOtherPlanNotice() {}
    func buyProOffer(shownPlan: String) -> BuyProOffer? { nil }
    func canBuyPro() -> Bool { sellsPro }
    func planNote(yearly: Bool, card: Bool) -> String { "" }
    let asksBeforeSignOut = false
    func putOffGuestSignIn() {}
    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String { "" }
    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan { .unchanged }
}
