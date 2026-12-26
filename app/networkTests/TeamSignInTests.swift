//
//  TeamSignInTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Signing in through a Team's own provider: when it is offered, the browser,
/// the way back, and whose sign-in is ever linked to a work account.
@MainActor
struct TeamSignInTests {

    // MARK: the button

    @Test func theButtonIsThereOnlyOnceAProviderWasFoundForTheAddress() {
        var screen = TeamLoginScreen(version: 1, email: "ada@harbor.example")
        for stateId in [SdkTeamLoginNone, SdkTeamLoginBrowser, SdkTeamLoginLink, SdkTeamLoginDone, SdkTeamLoginPending] {
            screen.stateId = stateId
            #expect(!screen.offers("ada@harbor.example"), "\(stateId)")
        }
        screen.stateId = SdkTeamLoginOffered
        #expect(screen.offers("ada@harbor.example"))
        #expect(screen.offers(" Ada@Harbor.example "))
        // found for the address before this one
        #expect(!screen.offers("bob@harbor.example"))
        #expect(!screen.offers(""))
    }

    @Test func everyErrorSaysWhatToDoAndBackingOutSaysNothing() {
        var screen = TeamLoginScreen(version: 1, stateId: SdkTeamLoginFailed, email: "a@b.example")
        let ids = [
            SdkTeamLoginErrorUnreachable, SdkTeamLoginErrorNotVerified, SdkTeamLoginErrorProviderGone,
            SdkTeamLoginErrorExpired, SdkTeamLoginErrorOwnSignIn, SdkTeamLoginErrorOtherAccount,
            SdkTeamLoginErrorOtherAddress, SdkTeamLoginErrorNoAccess, SdkTeamLoginErrorBusy, "new_error",
        ]
        let words = ids.map { id -> String? in
            screen.errorId = id
            return screen.error("a@b.example")
        }
        #expect(Set(words.compactMap { $0 }).count == ids.count)
        screen.errorId = SdkTeamLoginErrorCancelled
        #expect(screen.error("a@b.example") == nil)
        screen.errorId = SdkTeamLoginErrorProviderGone
        #expect(!screen.offers("a@b.example"))
    }

    // MARK: the browser and the way back

    @Test func thePageOpensOnceForEachOpenId() async {
        let team = Harness()
        await team.follow()
        team.login.set { $0.stateId = SdkTeamLoginBrowser; $0.page = TeamSecret("https://id.harbor.example/a"); $0.openId = 1 }
        await team.settled()
        team.login.set { $0.stateId = SdkTeamLoginBrowser }
        await team.settled()
        #expect(team.pages.opened == ["https://id.harbor.example/a"])
        team.login.set { $0.page = TeamSecret("https://id.harbor.example/b"); $0.openId = 2 }
        await team.settled()
        #expect(team.pages.opened.count == 2)
    }

    @Test func aClosedPageIsACancelAndALatePageIsNot() async {
        let team = Harness()
        await team.follow()
        team.login.set { $0.stateId = SdkTeamLoginBrowser; $0.page = TeamSecret("https://id.harbor.example/a"); $0.openId = 1 }
        await team.settled()
        let ended = team.pages.ended
        ended?(.left)
        #expect(team.login.calls.contains("cancel"))
        team.login.clear()
        team.login.set { $0.page = TeamSecret("https://id.harbor.example/b"); $0.openId = 2 }
        await team.settled()
        ended?(.left)
        #expect(!team.login.calls.contains("cancel"))
    }

    @Test func onlyTheReturnOfATeamsSignInIsTaken() async throws {
        let team = Harness()
        await team.follow()
        for address in ["urnetwork://widget/connect", "https://ur.io/", "urnetwork://bittensor-sign-message?x=1"] {
            #expect(!team.signIn.take(try #require(URL(string: address))))
        }
        #expect(!team.login.calls.contains("return"))
        #expect(team.signIn.take(try Harness.returned()))
        #expect(team.login.calls.contains("return"))
    }

    /// The browser can bring the person back to an app that started again.
    @Test func aReturnAfterANewStartGoesToTheAttemptThatWasKept() async throws {
        let store = FakeStore()
        let before = Harness(store: store)
        await before.follow()
        before.login.encodes = "attempt"
        before.login.set { $0.stateId = SdkTeamLoginBrowser; $0.page = TeamSecret("https://id.harbor.example/a"); $0.openId = 1 }
        await before.settled()
        #expect(store.text()?.isEmpty == false)

        let after = Harness(store: store)
        // before there is a window to follow with
        #expect(after.signIn.take(try Harness.returned()))
        await after.follow()
        let restored = try #require(after.login.calls.firstIndex(of: "restore attempt"))
        let returned = try #require(after.login.calls.firstIndex(of: "return"))
        #expect(restored < returned)
    }

    @Test func whatIsKeptIsForItsServerAloneAndGoesOnceNothingWaits() async {
        let store = FakeStore()
        let team = Harness(store: store)
        await team.follow()
        team.login.encodes = "attempt"
        team.login.set { $0.stateId = SdkTeamLoginBrowser }
        await team.settled()
        let other = Harness(store: store)
        await other.follow(server: "https://other.example")
        #expect(!other.login.calls.contains("restore attempt"))

        let kept = FakeStore()
        let again = Harness(store: kept)
        await again.follow()
        again.login.encodes = "attempt"
        again.login.set { $0.stateId = SdkTeamLoginLink }
        await again.settled()
        #expect(kept.text() != nil)
        again.login.encodes = nil
        again.login.set { $0.stateId = SdkTeamLoginPending }
        await again.settled()
        #expect(kept.text() == nil)
    }

    // MARK: whose sign-in is linked

    @Test func aSignInMadeWhereItWasAskedIsLinkedAndTheTeamsIsUsed() async {
        let team = Harness()
        await team.follow()
        team.login.set { $0.stateId = SdkTeamLoginLink }
        await team.settled()
        let ask = team.signIn.ask
        #expect(ask != nil)
        let signedIn = Task { await team.signIn.signedIn(.created("own"), asked: ask) }
        await team.settled()
        #expect(team.login.calls.contains("link own"))
        team.login.byJwt = "teams"
        team.login.set { $0.stateId = SdkTeamLoginDone }
        #expect(await signedIn.value == .existing("teams"))
        // and it isn't given to the page once more
        #expect(!team.signIn.holdsLogin)
        #expect(team.signIn.takeLogin() == nil)
    }

    @Test func aSignInFromElsewhereIsNeverLinked() async {
        let team = Harness()
        await team.follow()
        // begun before the question, so its page had none
        #expect(await team.signIn.signedIn(.existing("before"), asked: nil) == .existing("before"))
        await team.follow()
        team.login.set { $0.stateId = SdkTeamLoginLink }
        await team.settled()
        #expect(await team.signIn.signedIn(.existing("a link's"), asked: nil) == .existing("a link's"))
        #expect(await team.signIn.signedIn(.existing("another's"), asked: TeamLinkAsk()) == .existing("another's"))
        #expect(!team.login.calls.contains { $0.hasPrefix("link") })
    }

    @Test func theirOwnSignInCountsWhereTheLinkFailsOrWaits() async {
        for (stateId, errorId) in [
            (SdkTeamLoginFailed, SdkTeamLoginErrorOtherAccount), (SdkTeamLoginPending, ""),
        ] {
            let team = Harness()
            await team.follow()
            team.login.set { $0.stateId = SdkTeamLoginLink }
            await team.settled()
            let ask = team.signIn.ask
            let signedIn = Task { await team.signIn.signedIn(.existing("own"), asked: ask) }
            await team.settled()
            team.login.set { $0.stateId = stateId; $0.errorId = errorId; $0.networkName = "Harbor" }
            await team.settled()
            // they read what came of it first
            #expect(team.signIn.notice != nil, "\(stateId)")
            team.signIn.closeNotice()
            #expect(await signedIn.value == .existing("own"), "\(stateId)")
        }
    }

    /// One that the server doesn't take is no sign-in to go on with.
    @Test func anOldSignInIsAskedForAgain() async {
        let team = Harness()
        await team.follow()
        team.login.set { $0.stateId = SdkTeamLoginLink }
        await team.settled()
        let first = team.signIn.ask
        let refused = Task { await team.signIn.signedIn(.existing("old"), asked: first) }
        await team.settled()
        team.login.set { $0.stateId = SdkTeamLoginFailed; $0.errorId = SdkTeamLoginErrorOwnSignIn }
        #expect(await refused.value == nil)
        let second = team.signIn.ask
        #expect(second != nil && second != first)
        let signedIn = Task { await team.signIn.signedIn(.existing("new"), asked: second) }
        await team.settled()
        #expect(team.login.calls.suffix(2) == ["link new", "open"])
        team.login.byJwt = "teams"
        team.login.set { $0.stateId = SdkTeamLoginDone; $0.errorId = "" }
        #expect(await signedIn.value == .existing("teams"))
    }

    @Test func aTeamsSignInIsTakenOnce() async {
        let team = Harness()
        await team.follow()
        team.login.byJwt = "teams"
        team.login.set { $0.stateId = SdkTeamLoginDone }
        await team.settled()
        #expect(team.signIn.holdsLogin)
        #expect(team.signIn.takeLogin() == .existing("teams"))
        #expect(team.signIn.takeLogin() == nil)
    }

    // MARK: what is private

    @Test func nothingOfItIsInADescription() {
        let screen = TeamLoginScreen(version: 1, page: TeamSecret("https://id.harbor.example/a?code=1"))
        #expect(!"\(screen)".contains("code=1"))
        #expect(!TeamSignInRequiredError.message.isEmpty)
        #expect(TeamSignInRequiredError.message(for: CancellationError()) == nil)
    }
}

// MARK: - what stands in for the sdk, the browser and the Keychain

@MainActor
private final class Harness {
    let pages = FakePages()
    let login = FakeLogin()
    let signIn: TeamSignIn

    init(store: FakeStore = FakeStore()) {
        signIn = TeamSignIn(store: store, pages: pages)
    }

    func follow(server: String = "https://api.example") async {
        let login = login
        signIn.follow(.init(server: server, open: { login }), id: server)
        await settled()
    }

    /// The holder's queue and the main queue have run what was asked so far.
    func settled() async {
        for _ in 0..<4 {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    static func returned() throws -> URL {
        try #require(URL(string: "urnetwork://oauth/sso?state=s&code=c"))
    }
}

@MainActor
private final class FakePages: TeamSignInPages {
    var opened: [String] = []
    var ended: (@MainActor (TeamSignInPageEnd) -> Void)?

    func open(_ page: URL, ended: @escaping @MainActor (TeamSignInPageEnd) -> Void) {
        opened.append(page.absoluteString)
        self.ended = ended
    }

    func close() {}
}

private final class FakeStore: TeamLoginStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    func text() -> String? { lock.withLock { value } }
    func set(_ text: String?) { lock.withLock { value = text } }
}

private final class FakeLogin: TeamLogin, @unchecked Sendable {
    private let lock = NSLock()
    private var screen = TeamLoginScreen(version: 1)
    private var made: [String] = []
    private var changed: (() -> Void)?
    private var encodedText: String?
    private var jwt: String?

    var calls: [String] { lock.withLock { made } }
    var encodes: String? {
        get { lock.withLock { encodedText } }
        set { lock.withLock { encodedText = newValue } }
    }
    var byJwt: String? {
        get { lock.withLock { jwt } }
        set { lock.withLock { jwt = newValue } }
    }

    func clear() { lock.withLock { made = [] } }

    func set(_ change: (inout TeamLoginScreen) -> Void) {
        let changed = lock.withLock { () -> (() -> Void)? in
            change(&screen)
            screen.version += 1
            return self.changed
        }
        changed?()
    }

    private func note(_ call: String) { lock.withLock { made.append(call) } }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        lock.withLock { self.changed = changed }
        return { [weak self] in self?.lock.withLock { self?.changed = nil } }
    }

    func start() { note("start") }
    func stop() { note("stop") }
    func close() { note("close") }
    func now() -> TeamLoginScreen { lock.withLock { screen } }
    func look(_ address: String) { note("look " + address) }
    func open() { note("open") }
    func cancel() { note("cancel") }
    func take(returned: TeamSecret) { note("return") }
    func link(_ byJwt: TeamSecret) { note("link " + byJwt.text) }
    func takeByJwt() -> TeamSecret? {
        lock.withLock {
            defer { jwt = nil }
            return TeamSecret(jwt ?? "")
        }
    }
    func encoded() -> TeamSecret? { TeamSecret(encodes ?? "") }
    func restore(_ encoded: TeamSecret) { note("restore " + encoded.text) }
}
