//
//  TeamLoginController.swift
//  URnetwork
//
//  Signing in through a Team's own identity provider, as the sdk's controller
//  has it (team_login_view_controller.go). It stands beside the person's own
//  ways to sign in, never in their place. TeamSignIn holds the app's one.
//
//  The provider's page, its return and every credential go from the sdk to
//  where they are used and back. None is in a log, an error or a description.
//

import Foundation
import URnetworkSdk

struct TeamLoginScreen: SidecarScreenValue, Equatable {
    var version: Int64 = 0
    /// an SdkTeamLogin*
    var stateId = SdkTeamLoginNone
    /// the address it was looked up for
    var email = ""
    /// the provider's page, opened once for each `openId`
    var page: TeamSecret?
    var openId: Int64 = 0
    /// written by a person, once the provider signed this one in
    var networkName = ""
    /// an SdkTeamLoginError*, "" for none
    var errorId = ""

    /// The provider confirmed a work account that belongs to no URnetwork
    /// account yet: the person signs in to theirs, or makes one, once.
    var asksForAccount: Bool { stateId == SdkTeamLoginLink }

    /// The person's own sign-in is asked for, and is linked. In every other
    /// state it is nobody's but theirs.
    var takesOwnSignIn: Bool {
        asksForAccount || stateId == SdkTeamLoginFailed && errorId == SdkTeamLoginErrorOwnSignIn
    }

    var isInBrowser: Bool { stateId == SdkTeamLoginBrowser }

    var isBusy: Bool {
        [SdkTeamLoginOpening, SdkTeamLoginFinishing, SdkTeamLoginLinking].contains(stateId)
    }

    /// "Continue with your Team's sign-in", on a page where `address` was
    /// entered: only once a provider was found for it. What the person began is
    /// shown wherever they are, since the browser can bring them to a new
    /// window.
    func offers(_ address: String) -> Bool {
        switch stateId {
        case SdkTeamLoginOffered:
            return isFor(address)
        case SdkTeamLoginFailed:
            return errorId != SdkTeamLoginErrorProviderGone && isShown(address)
        default:
            return isBusy
        }
    }

    /// Why it didn't work; nil for nothing to say, as after the person backed
    /// out themselves.
    func error(_ address: String) -> String? {
        stateId == SdkTeamLoginFailed && isShown(address) ? errorWords : nil
    }

    var errorWords: String? {
        switch errorId {
        case "", SdkTeamLoginErrorCancelled:
            return nil
        case SdkTeamLoginErrorProviderUnavailable, SdkTeamLoginErrorUnreachable:
            return String(localized: "Your Team’s sign-in doesn’t answer. Try again later.")
        case SdkTeamLoginErrorNotVerified:
            return String(localized: "Your Team’s sign-in couldn’t be checked. Try again. If it happens again, tell an admin of your Team.")
        case SdkTeamLoginErrorProviderGone:
            return String(localized: "Your Team no longer uses this sign-in. Sign in another way.")
        case SdkTeamLoginErrorExpired:
            return String(localized: "This sign-in is no longer valid. Try again.")
        case SdkTeamLoginErrorOwnSignIn:
            return String(localized: "Sign in to your URnetwork account again.")
        case SdkTeamLoginErrorOtherAccount:
            return String(localized: "Your work account belongs to another URnetwork account. Sign in to that one, or ask an admin of your Team.")
        case SdkTeamLoginErrorOtherAddress:
            return String(localized: "Choose your work account at the provider. This one has another address.")
        case SdkTeamLoginErrorNoAccess:
            return String(localized: "You’re not in this Team. Ask an admin of the Team.")
        case SdkTeamLoginErrorBusy:
            return String(localized: "Too many tries. Wait a few minutes, then try again.")
        case SdkSessionErrorCodeLimitReached:
            return SessionLimitReachedError.message
        default:
            return String(localized: "Something went wrong. Please try again later.")
        }
    }

    private func isFor(_ address: String) -> Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return !address.isEmpty && address.caseInsensitiveCompare(email) == .orderedSame
    }

    /// It is this address's, or a new window's, where none is entered yet.
    private func isShown(_ address: String) -> Bool {
        isFor(address) || address.isEmpty
    }
}

/// The sdk's controller, so that a test can stand in for it. Every call returns
/// at once, from any thread.
protocol TeamLogin: AnyObject {
    func listen(_ changed: @escaping () -> Void) -> () -> Void
    func start()
    func stop()
    func close()
    func now() -> TeamLoginScreen

    func look(_ address: String)
    func open()
    func cancel()
    func take(returned: TeamSecret)
    func link(_ byJwt: TeamSecret)
    /// Once, of a sign-in that is done.
    func takeByJwt() -> TeamSecret?

    /// What a process that ends would lose, nil while there is nothing.
    func encoded() -> TeamSecret?
    func restore(_ encoded: TeamSecret)
}

final class SdkTeamLogin: TeamLogin {
    private let login: SdkTeamLoginViewController

    init?(_ api: SdkApi) {
        guard let login = api.openTeamLoginViewController(ApiBrowserSignIn.platform) else { return nil }
        self.login = login
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = login.add(TeamLoginChanges(changed))
        return { sub?.close() }
    }

    func start() { login.start() }
    func stop() { login.stop() }
    func close() { login.close() }

    func now() -> TeamLoginScreen {
        guard let snapshot = login.getSnapshot() else { return TeamLoginScreen() }
        return TeamLoginScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            email: snapshot.email,
            page: TeamSecret(snapshot.url),
            openId: snapshot.openId,
            networkName: snapshot.networkName,
            errorId: snapshot.errorId
        )
    }

    func look(_ address: String) { login.look(address) }
    func open() { login.open() }
    func cancel() { login.cancel() }
    func take(returned: TeamSecret) { login.return(returned.text) }
    func link(_ byJwt: TeamSecret) { login.link(byJwt.text) }
    func takeByJwt() -> TeamSecret? { TeamSecret(login.takeByJwt()) }
    func encoded() -> TeamSecret? { TeamSecret(login.encode()) }
    func restore(_ encoded: TeamSecret) { login.restore(encoded.text) }
}

/// The controller's listener, on an sdk thread.
private final class TeamLoginChanges: NSObject, SdkTeamLoginViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamLoginChanged() {
        changed()
    }
}

/// The controller as SidecarScreenHolder runs it, with what the app's end would
/// lose kept beside it.
final class TeamLoginController: SidecarScreenController, @unchecked Sendable {
    let login: TeamLogin
    private let kept: TeamLoginKept
    /// the api it signs in on, which alone may hear of what is kept
    private let server: String

    private let lock = NSLock()
    private var isOver = false

    init(_ login: TeamLogin, kept: TeamLoginKept, server: String) {
        self.login = login
        self.kept = kept
        self.server = server
        // before anything else is asked of it
        if let encoded = kept.value(of: server) {
            login.restore(encoded)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void { login.listen(changed) }
    func start() { login.start() }
    func stop() { login.stop() }

    func close() {
        login.close()
        if lock.withLock({ isOver }) {
            kept.set(nil, of: server)
        }
    }

    /// The sign-in is over: what is kept of it goes once this closes.
    func end() {
        lock.withLock { isOver = true }
    }

    func read(after held: TeamLoginScreen?) -> TeamLoginScreen? {
        let screen = login.now()
        // before the page is opened, whose browser can take this process
        kept.set(login.encoded(), of: server)
        return screen
    }
}
