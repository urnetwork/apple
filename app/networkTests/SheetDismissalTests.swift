//
//  SheetDismissalTests.swift
//  networkTests
//
//  On the Mac a sheet closes on a click outside and on Escape
//  (SheetDismissal). The rules and the close action are driven directly; what
//  the sheets hand them is read from the sources, since no unit test can click
//  outside a sheet.
//

import Foundation
import Testing
@testable import URnetwork

#if os(macOS)

struct SheetGestureTests {

    private func answerToClick(
        _ press: SheetPress = SheetPress(),
        endsOverSheet: Bool = false,
        on sheet: SheetStanding = SheetStanding()
    ) -> SheetGesture.Answer {
        var gesture = SheetGesture()
        let first = gesture.press(press, on: sheet)
        let second = gesture.release(overSheet: endsOverSheet, at: press.time, on: sheet)
        // the window below sees both ends of a press or neither
        #expect((first == .pass) == (second == .pass))
        #expect(!gesture.isPressed)
        return second
    }

    @Test func aClickOutsideCloses() {
        #expect(answerToClick() == .close)
    }

    @Test func theSheetClosesOnTheReleaseAndNothingBelowGetsThePress() {
        var gesture = SheetGesture()
        let answer = gesture.press(SheetPress(), on: SheetStanding())
        #expect(answer == .swallow)
        #expect(gesture.isPressed)
    }

    @Test func aPressThatEndsOverTheSheetDoesNotClose() {
        #expect(answerToClick(endsOverSheet: true) == .swallow)
    }

    // selecting text and letting go outside: the press began in the sheet
    @Test func aPressThatBeganInTheSheetDoesNotClose() {
        #expect(answerToClick(SheetPress(isUnder: false)) == .pass)
    }

    @Test func theTitleBarStillMovesTheWindow() {
        #expect(answerToClick(SheetPress(isTitleBar: true)) == .pass)
    }

    @Test func theSecondClickOfADoubleClickDoesNotClose() {
        #expect(answerToClick(SheetPress(clickCount: 2)) == .pass)
    }

    // Control and the left button are the Mac's right click
    @Test func aRightClickDoesNotClose() {
        #expect(answerToClick(SheetPress(isRightClick: true)) == .pass)
    }

    // the first click closed the sheet: a button under it isn't pressed by the
    // second, whether or not another sheet has the keyboard by then
    @Test func theRestOfTheClickThatClosedReachesNothing() {
        for sheet in [nil, SheetStanding()] {
            var gesture = SheetGesture()
            var answers: [SheetGesture.Answer] = []
            for count in [1, 2, 3] {
                answers.append(gesture.press(SheetPress(clickCount: count), on: count == 1 ? SheetStanding() : sheet))
                answers.append(gesture.release(overSheet: false, at: 1, on: SheetStanding()))
            }
            #expect(answers == [.swallow, .close, .swallow, .swallow, .swallow, .swallow])
            // a new click is one again
            answers = [gesture.press(SheetPress(), on: nil)]
            answers.append(gesture.release(overSheet: false, at: 1, on: SheetStanding()))
            #expect(answers == [.pass, .pass])
        }
    }

    // the click that opened the sheet, and the one that brings the app back
    // from a wallet: the sheet has the keyboard only after it
    @Test func aClickFromBeforeTheSheetHadTheKeyboardDoesNotClose() {
        #expect(answerToClick(SheetPress(time: 5), on: SheetStanding(keySince: 5)) == .pass)
        #expect(answerToClick(SheetPress(time: 5), on: SheetStanding(isKey: false)) == .pass)
        #expect(answerToClick(SheetPress(time: 5.1), on: SheetStanding(keySince: 5)) == .close)
    }

    @Test func onlyTheTopLayerCloses() {
        let covered = SheetStanding(isTop: false)
        #expect(answerToClick(on: covered) == .pass)
        #expect(SheetGesture().escape(SheetEscape(), on: covered) == .pass)
    }

    @Test func aLayerThatOpensDuringThePressKeepsTheSheet() {
        var gesture = SheetGesture()
        _ = gesture.press(SheetPress(), on: SheetStanding())
        let answer = gesture.release(overSheet: false, at: 2, on: SheetStanding(isTop: false))
        #expect(answer == .swallow)
    }

    @Test func escapeCloses() {
        #expect(SheetGesture().escape(SheetEscape(), on: SheetStanding()) == .close)
    }

    @Test func escapeBelongsToTheInputMethodAndToThePage() {
        #expect(SheetGesture().escape(SheetEscape(isComposing: true), on: SheetStanding()) == .pass)
        #expect(SheetGesture().escape(SheetEscape(isInPage: true), on: SheetStanding()) == .pass)
    }

    @Test func aHeldDownEscapeClosesOneLayer() {
        #expect(SheetGesture().escape(SheetEscape(isRepeat: true), on: SheetStanding()) == .swallow)
    }

    @Test func aHeldSheetStays() {
        let held = SheetStanding(hold: .held)
        #expect(answerToClick(on: held) == .pass)
        #expect(SheetGesture().escape(SheetEscape(time: 10_000), on: held) == .swallow)
    }

    @Test func aWaitingSheetStaysForAMinute() {
        let waiting = SheetStanding(hold: .waiting, waitingSince: 100)
        #expect(answerToClick(SheetPress(time: 159), on: waiting) == .pass)
        #expect(SheetGesture().escape(SheetEscape(time: 159), on: waiting) == .swallow)
        #expect(answerToClick(SheetPress(time: 160), on: waiting) == .close)
        #expect(SheetGesture().escape(SheetEscape(time: 160), on: waiting) == .close)
    }

    @Test func theStricterHoldWins() {
        #expect(SheetHold.free.joined(.waiting) == .waiting)
        #expect(SheetHold.held.joined(.waiting) == .held)
        #expect(SheetHold.waiting.joined(.free) == .waiting)
    }
}

@MainActor
struct SheetCloserTests {

    // before, Escape closed the upgrade sheet and the Solana sign-in without
    // what their x cleans up
    @Test func closingRunsTheSheetsOwnActionInPlaceOfAPlainDismiss() {
        let closer = SheetCloser()
        var log: [String] = []
        closer.dismiss = { log.append("dismiss") }
        closer.close()
        let owner = UUID()
        closer.addCloseAction({ log.append("x") }, owner: owner, depth: 0)
        closer.close()
        closer.removeCloseAction(owner: owner)
        closer.close()
        #expect(log == ["dismiss", "x", "dismiss"])
    }

    // one part of a sheet replaces another: the new one appears first
    @Test func aPartThatLeavesKeepsTheNextOnesAction() {
        let closer = SheetCloser()
        var closed = ""
        let first = UUID()
        closer.addCloseAction({ closed = "first" }, owner: first, depth: 0)
        closer.addCloseAction({ closed = "second" }, owner: UUID(), depth: 0)
        closer.close()
        #expect(closed == "second")
        closed = ""
        closer.removeCloseAction(owner: first)
        closer.close()
        #expect(closed == "second")
    }

    // the offer page in the offer sheet: its decline counts whichever of the
    // two appeared or rendered last
    @Test func theInnermostPartsActionCounts() {
        for innerFirst in [true, false] {
            let closer = SheetCloser()
            var closed = ""
            let sheet = UUID()
            let page = UUID()
            let addSheet = { closer.addCloseAction({ closed = "sheet" }, owner: sheet, depth: 0) }
            let addPage = { closer.addCloseAction({ closed = "page" }, owner: page, depth: 1) }
            if innerFirst {
                addPage()
                addSheet()
            } else {
                addSheet()
                addPage()
            }
            closer.updateCloseAction({ closed = "sheet again" }, owner: sheet)
            closer.close()
            #expect(closed == "page")

            closer.removeCloseAction(owner: page)
            closer.close()
            #expect(closed == "sheet again")
        }
    }

    @Test func aPartThatRendersWhileItDoesNotShowClosesNothing() {
        let closer = SheetCloser()
        var closed = ""
        closer.dismiss = { closed = "dismiss" }
        closer.updateCloseAction({ closed = "hidden" }, owner: UUID())
        closer.close()
        #expect(closed == "dismiss")
    }

    @Test func theStrictestPartHoldsTheSheet() {
        let closer = SheetCloser()
        let phrase = UUID()
        let form = UUID()
        closer.addHold(.held, owner: phrase)
        closer.addHold(.free, owner: form)
        #expect(closer.hold == .held)
        closer.updateHold(.free, owner: phrase)
        #expect(closer.hold == .free)
        // rendered, but not shown
        closer.updateHold(.held, owner: UUID())
        #expect(closer.hold == .free)
    }

    @Test func aPartThatLeavesLetsGo() {
        let closer = SheetCloser()
        let page = UUID()
        closer.addHold(.held, owner: page)
        closer.removeHold(owner: page)
        #expect(closer.hold == .free)
    }

    // the minute counts from the wait, not from a render or from before a hold
    @Test func theWaitCountsFromItsStart() {
        let closer = SheetCloser()
        let request = UUID()
        let secret = UUID()
        closer.addHold(.waiting, owner: request, at: 100)
        closer.updateHold(.waiting, owner: request, at: 130)
        #expect(closer.waitingSince == 100)
        closer.addHold(.held, owner: secret, at: 140)
        closer.removeHold(owner: secret, at: 150)
        #expect(closer.hold == .waiting)
        #expect(closer.waitingSince == 150)
    }

    @Test func aSheetWithoutAWindowIsNeverClosed() {
        #expect(!SheetCloser().standing.isKey)
        #expect(!SheetCloser().standing.isTop)
    }
}

@MainActor
struct SheetDraftsTests {

    @Test func aDraftIsKeptUntilItIsUsedOrTheUserSignsOut() {
        let drafts = SheetDrafts()
        drafts.keep("a.example", as: SheetDraftName.networkServerHost)
        drafts.keep(["b.example"], as: SheetDraftName.splitRuleHosts)
        #expect(drafts.draft(SheetDraftName.networkServerHost, of: String.self) == "a.example")

        drafts.clear(SheetDraftName.networkServerHost)
        #expect(drafts.draft(SheetDraftName.networkServerHost, of: String.self) == nil)
        #expect(drafts.draft(SheetDraftName.splitRuleHosts, of: [String].self) == ["b.example"])

        drafts.clearAll()
        #expect(drafts.draft(SheetDraftName.splitRuleHosts, of: [String].self) == nil)
    }
}

struct RefundCodeSaveTests {

    // Cancel, or a write that fails: the buyer doesn't have the code yet
    @Test func onlyAWrittenFileCountsAsSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("refund-code-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var saves = 0

        try CryptoRefundCode.write("code", to: nil, saved: { saves += 1 })
        #expect(saves == 0)

        let missing = folder.appendingPathComponent("missing/code.txt")
        #expect(throws: (any Error).self) {
            try CryptoRefundCode.write("code", to: missing, saved: { saves += 1 })
        }
        #expect(saves == 0)

        let file = folder.appendingPathComponent("code.txt")
        try CryptoRefundCode.write("code", to: file, saved: { saves += 1 })
        #expect(saves == 1)
        #expect(try String(contentsOf: file, encoding: .utf8) == "code")
    }
}

#endif

/// What the sources hand to the shared code.
struct SheetDismissalWiringTests {

    // …/apple/app/networkTests/SheetDismissalTests.swift -> …/apple/app/network
    private static let networkRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: networkRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The lines of code, without comments.
    private static func codeLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("*") || trimmed.hasPrefix("/*") {
                return nil
            }
            return line.range(of: " // ").map { String(line[..<$0.lowerBound]) } ?? line
        }
    }

    /// `source` without the parts that only another system builds. The
    /// branches of a condition that isn't about the system all stay.
    private static func macPart(_ source: String) -> String {
        // for each open #if, whether its branch is built, and whether the Mac
        // took one of its branches already
        var branches: [(isBuilt: Bool, isTaken: Bool)] = []
        func onMac(_ condition: Substring) -> Bool? {
            switch condition.trimmingCharacters(in: .whitespaces) {
            case "os(macOS)", "!os(iOS)": return true
            case "os(iOS)", "!os(macOS)": return false
            default: return nil
            }
        }
        var lines: [String] = []
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") {
                let answer = onMac(trimmed.dropFirst(4))
                branches.append((answer != false, answer == true))
            } else if trimmed.hasPrefix("#elseif "), let last = branches.popLast() {
                let answer = onMac(trimmed.dropFirst(8))
                branches.append((!last.isTaken && answer != false, last.isTaken || answer == true))
            } else if trimmed.hasPrefix("#else"), let last = branches.popLast() {
                branches.append((!last.isTaken, true))
            } else if trimmed.hasPrefix("#endif") {
                _ = branches.popLast()
            } else if branches.allSatisfy(\.isBuilt) {
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    @Test func theMacsPartLeavesOutWhatOnlyAPhoneBuilds() {
        let source = """
            a
            #if os(iOS)
            phone
            #if DEBUG
            phone debug
            #endif
            #elseif os(macOS)
            mac
            #else
            neither
            #endif
            #if DIRECT_DOWNLOAD
            direct
            #else
            store
            #endif
            #if !os(iOS)
            not phone
            #else
            phone again
            #endif
            #if os(iOS)
            phone alone
            #else
            else mac
            #endif
            b
            """
        #expect(Self.macPart(source).components(separatedBy: "\n") == [
            "a", "mac", "direct", "store", "not phone", "else mac", "b",
        ])
    }

    /// Each file's code that the Mac builds, by its path under `network`.
    private static func macSources() throws -> [String: [String]] {
        let root = networkRoot.standardizedFileURL.path
        let enumerator = try #require(FileManager.default.enumerator(atPath: root))
        var sources: [String: [String]] = [:]
        while let path = enumerator.nextObject() as? String {
            guard path.hasSuffix(".swift"), !path.hasPrefix("iOS/"), !path.hasSuffix("-iOS.swift") else {
                continue
            }
            sources[path] = codeLines(macPart(try source(path)))
        }
        try #require(!sources.isEmpty, "no sources under \(root)")
        return sources
    }

    /// How often each file's code matches `pattern`; files without a match
    /// are left out.
    private static func matches(_ pattern: String, in sources: [String: [String]]) throws -> [String: Int] {
        let expression = try NSRegularExpression(pattern: pattern)
        return sources.compactMapValues { lines -> Int? in
            let count = lines.reduce(0) { count, line in
                count + expression.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
            }
            return count == 0 ? nil : count
        }
    }

    /// A new sheet or popover goes through sheetOffTheFold or signedInSheet,
    /// which close it on a click outside and on Escape. SwiftUI's own take
    /// isPresented: or item: first, here or on the next line; a view's own
    /// function that is called sheet takes something else.
    @Test func everySheetGoesThroughTheSharedCode() throws {
        let direct = try Self.matches(
            #"(?<!\w)(?<!func )(sheet|popover)\(\s*(isPresented:|item:|$)"#,
            in: try Self.macSources()
        )
        #expect(direct == [
            // the shared code itself
            "Shared/Extensions/FoldPresentation.swift": 2,
            // its own sheet, since sheetOffTheFold would move it on an iPhone
            "Shared/Views/HotspotProxyView.swift": 1,
        ])
        let shared = try Self.source("Shared/Extensions/FoldPresentation.swift")
        #expect(shared.components(separatedBy: ".modifier(SheetDismissal())").count - 1 == 2)
        let hotspot = try Self.source("Shared/Views/HotspotProxyView.swift")
        #expect(hotspot.components(separatedBy: ".modifier(SheetDismissal())").count - 1 == 1)
    }

    /// A new AppKit alert, panel or window says here why it is one: the
    /// system's own dialogs keep the system's ways to close.
    @Test func noNewAppKitDialogs() throws {
        let direct = try Self.matches(
            #"\b(NSAlert|NSPanel|NSPopover|NSWindow|NSOpenPanel|NSSavePanel)\("#,
            in: try Self.macSources()
        )
        #expect(direct == [
            // before a purchase, on the App Store build
            "Shared/Billing/ConnectionAwareSubscriptionStore.swift": 2,
            // the bank's window, and the checkout page's own questions
            "Shared/Billing/StripeCheckoutView.swift": 2,
            // the save panel, and a file that could not be written
            "Shared/Views/CryptoPay/RefundCodeView.swift": 2,
            // the Applications folder for an update
            "Shared/Updater/DirectUpdater.swift": 1,
            // the save panel for a file from a mail
            "Main/Sidecar/Burner/Mail/MailFileSheet.swift": 1,
            // a browser's own folder, which macOS opens to the app only once
            // the person picks it
            "Main/Sidecar/Burner/Browsers/MacBrowserManifests.swift": 1,
            // before the app quits, also with no window open
            "Shared/Sidecar/Core/QuitQuestion.swift": 1,
            // nobody sees this one: it keeps a web view running
            "Shared/Sidecar/Core/SidecarGoAppEngines.swift": 1,
        ])
    }

    /// What keeps a sheet open says so to the shared code, not only to the
    /// system.
    @Test func holdsGoThroughTheSharedCode() throws {
        let sources = try Self.macSources()
        #expect(try Self.matches(#"\binteractiveDismissDisabled\("#, in: sources).keys.sorted() == [
            "Shared/Extensions/SheetDismissal.swift",
        ])
        #expect(try Self.matches(#"\.sheetHeld\("#, in: sources).keys.sorted() == [
            "Authenticate/CreateNetworkInstant/CreateNetworkInstantView.swift",
            "Authenticate/CreateNetworkInstant/SeedphraseDisplayView.swift",
            "Main/Account/ApiKeys/ApiKeysView.swift",
            "Main/Account/Earnings/EarningsView.swift",
            "Main/Account/Settings/SettingsView.swift",
            "Main/Account/Settings/UnsavedSeedphraseSheet.swift",
            "Main/Sidecar/Bridge/NetworkShares/NetworkSharesSheets.swift",
            "Main/Sidecar/Files/Links/FileLinkSheets.swift",
            "Main/Sidecar/SetUp/SetUpView.swift",
            "Main/Sidecar/Team/TeamAddSheet.swift",
            "Main/Sidecar/Team/TeamAuditView.swift",
            "Main/Sidecar/Team/TeamSignInView.swift",
            "Shared/Billing/StripeCheckoutView.swift",
            "Shared/Views/CryptoPay/RefundCodeView.swift",
        ])
    }

    /// The answer to a yes to the trial question shows only in the sheet that
    /// asks: a click outside lost a declined card. It waits, a minute at most,
    /// and says that it is still working. The question itself closes at once.
    @Test func theTrialQuestionWaitsForItsAnswer() throws {
        let source = try Self.source("Shared/Billing/TrialQuestionView.swift")
        #expect(source.contains(".sheetWaits(state.isAnswering)"))
        #expect(source.contains("StillWorkingText(active: state.isAnswering)"))
        #expect(!source.contains(".sheetHeld("))
    }

    /// A recovery phrase is shown once: the Mac's sheets that show it are held
    /// where they open, not only inside its NavigationStack.
    @Test func theSheetsOfARecoveryPhraseAreHeld() throws {
        for path in [
            "Authenticate/CreateNetworkInstant/CreateNetworkInstantView.swift",
            "Main/Account/Settings/SettingsView.swift",
            "Main/Account/Settings/UnsavedSeedphraseSheet.swift",
        ] {
            let source = try Self.source(path)
            // the iPhone's is the first
            let phrase = try #require(source.range(of: "SeedphraseDisplayView(", options: .backwards))
            #expect(source[phrase.upperBound...].prefix(500).contains(".sheetHeld(true)"), "\(path)")
        }
    }

    /// A sheet of Main/Sidecar that gives a secret once is held until it was
    /// copied; the recovery words, which aren't copied, while they show.
    @Test func theSidecarSheetsOfASecretGivenOnceAreHeld() throws {
        for (path, hold) in [
            // the Team's key
            ("Team/TeamAddSheet.swift", "form.isSending || form.isDone && form.secret != nil && !isCopied"),
            // its webhook's key
            ("Team/TeamAuditView.swift", "change.isSending || change.secret != nil && !isCopied"),
            // the sync token of the company's sign-in
            ("Team/TeamSignInView.swift", "sync.secret != nil && !isCopied"),
            // the share code for another network
            ("Bridge/NetworkShares/NetworkSharesSheets.swift", "!isCopied"),
            // a file's link
            ("Files/Links/FileLinkSheets.swift", "isRunning || isDone && !isCopied"),
            // the recovery words
            ("SetUp/SetUpView.swift", "screen?.words != nil || isConfirming"),
        ] {
            let source = try Self.source("Main/Sidecar/" + path)
            #expect(source.contains(".sheetHeld(\(hold))"), "\(path)")
        }
    }

    /// The closer keeps the closure and the modifier keeps the closer: with
    /// the modifier in the closure no sheet's closer would ever go.
    @Test func theSheetsDismissDoesNotKeepItsCloser() throws {
        let source = try Self.source("Shared/Extensions/SheetDismissal.swift")
        #expect(source.contains("dismiss: { [dismiss] in dismiss() }"))
        #expect(!source.contains("dismiss: { dismiss() }"))
    }

    /// "Use default network" changes the fields as it applies them, and the
    /// change is kept as a draft after that: the drafts go with the sheet.
    @Test func theServerSheetsDraftsGoAfterItsFieldsLastChange() throws {
        let source = try Self.source("Shared/Views/NetworkServerSheet/NetworkServerSheet.swift")
        let clear = try #require(source.range(of: "SheetDrafts.shared.clear("))
        let gone = try #require(source.range(of: ".onDisappear {"))
        let apply = try #require(source.range(of: "private func apply("))
        #expect(gone.upperBound < clear.lowerBound && clear.upperBound < apply.lowerBound)
        #expect(source[apply.upperBound...].contains("isApplied = true"))
    }

    /// The sheets whose x cleans up: closing any other way runs the same.
    @Test func theSheetsWhoseCloseButtonCleansUpNameItsAction() throws {
        for (path, action) in [
            // the purchase attempt
            ("Shared/Views/UpgradeSubscriptionSheet.swift", "close"),
            ("Shared/Views/Introduction/OnboardingOfferSheet.swift", "close"),
            // the introduction, finished on the screens after a purchase
            ("Shared/Views/Introduction/IntroductionView.swift", "close"),
            // the wallet attempt
            ("Authenticate/LoginInitial/LoginInitialView.swift", "closeSolanaSignIn"),
            // the last save's error
            ("Main/Leaderboard/PointsLeaderboardTab.swift", "closeEmojiSheet"),
        ] {
            let source = try Self.source(path)
            #expect(source.contains(".onSheetClose(\(action))"), "\(path)")
            #expect(
                source.contains("ismiss: \(action)"),
                "\(path): its close button runs something else"
            )
        }
    }

    /// Closing the offer page is "Continue with the free plan": the offer is
    /// declined and the introduction finished.
    @Test func closingTheOfferPageDeclinesTheOffer() throws {
        let page = try Self.source("Shared/Views/Introduction/IntroductionOfferView.swift")
        let start = try #require(page.range(of: ".onSheetClose {"))
        let action = page[start.upperBound...].prefix(while: { $0 != "}" })
        #expect(action.contains("decline(SdkOfferDeclineControlSystemDismiss, then: continueFree)"))
        // a second Escape while the sheet goes doesn't count again
        let decline = try #require(page.range(of: "private func decline("))
        let declined = page[decline.upperBound...].prefix(400)
        let once = try #require(declined.range(of: "guard !isDeclined else { return }"))
        let counted = try #require(declined.range(of: "offerDeclined("))
        #expect(once.upperBound < counted.lowerBound)
        // and that link finishes the introduction
        #expect(try Self.source("Shared/Views/Introduction/IntroductionView.swift").contains("continueFree: close,"))
    }

    /// Every sheet that sells ends the card checkout as it goes: the upgrade
    /// sheets wherever they are closed, by their close action and for a Team's
    /// own plan, the two that show the offer page, which closes in its own
    /// way, as they disappear.
    @Test func theSheetsThatSellEndTheirCheckout() throws {
        for (path, close) in [
            ("Main/Account/AccountRootView.swift", "viewModel.isPresentedUpgradeSheet = false"),
            ("Main/Connect/ConnectView-macOS.swift", "connectViewModel.isPresentedUpgradeSheet = false"),
            ("Main/Connect/ConnectView-iOS.swift", "connectViewModel.isPresentedUpgradeSheet = false"),
        ] {
            let closes = try Self.source(path).components(separatedBy: close).dropFirst()
            #expect(closes.count == 2, "\(path)")
            for rest in closes {
                // in the same closure
                let action = rest.prefix(while: { $0 != "}" })
                #expect(action.contains(".resetPurchaseState()"), "\(path)")
            }
        }
        for (path, start) in [
            ("Shared/Views/Introduction/OnboardingOfferSheet.swift", ".onDisappear {"),
            ("Shared/Views/Introduction/IntroductionView.swift", ".onDisappear {"),
        ] {
            let source = try Self.source(path)
            let from = try #require(source.range(of: start, options: .backwards), "\(path)")
            #expect(source[from.upperBound...].prefix(400).contains(" subscriptionStore.resetPurchaseState()"), "\(path)")
        }
    }

    /// The one overlay of its own closes on Escape and beside its text.
    @Test func theCelebrationCloses() throws {
        let source = try Self.source("Shared/Views/ReferralRoyalty/ReferralRoyalty.swift")
        let start = try #require(source.range(of: "struct ReferralCelebrationOverlay: View {"))
        let overlay = source[start.upperBound...]
        #expect(overlay.contains(".keyboardShortcut(.cancelAction)"))
        #expect(overlay.components(separatedBy: "onDismiss()").count - 1 == 3)
    }

    /// The refund code's sheet lets go once the code is copied or its file is
    /// written.
    @Test func aCopiedOrSavedRefundCodeLetsGo() throws {
        let source = try Self.source("Shared/Views/CryptoPay/RefundCodeView.swift")
        #expect(source.contains(".sheetHeld(onCard && !kept)"))
        #expect(source.components(separatedBy: "kept = true").count - 1 == 2)
        let save = try #require(source.range(of: "saveText(CryptoRefundCode.fileText("))
        #expect(source[save.upperBound...].prefix(120).contains("kept = true"))
        #expect(source.contains("try CryptoRefundCode.write("))
    }

    /// Drafts go with the account.
    @Test func signingOutDropsTheDrafts() throws {
        let source = try Self.source("Shared/ViewModels/DeviceManager.swift")
        let start = try #require(source.range(of: "    func logout("))
        let end = try #require(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex))
        #expect(source[start.upperBound..<end.lowerBound].contains("SheetDrafts.shared.clearAll()"))
    }

    /// Codes, passwords and keys are never kept.
    @Test func noDraftHoldsASecret() throws {
        for (path, lines) in try Self.macSources() {
            for line in lines where line.contains(".keepsSheetDraft(") {
                for secret in ["assword", "balanceCode", "currentCode", "newCode", "apiKey", "phrase"] {
                    #expect(!line.contains(secret), "\(path) keeps \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }
}
