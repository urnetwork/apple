//
//  TeamSignIn.swift
//  URnetwork
//
//  The app's one sign-in through a Team's own identity provider. The process
//  has it, not a page: the provider's page is in the browser, and the person
//  can come back to a new window, or to an app that started again.
//
//  A sign-in of the person's own is linked to their work account only where
//  they were asked for one here and then made it on the page that asked
//  (NetworkLoginRequest.teamLink). One that comes from anywhere else, such as
//  a link, an auth code or a switch of networks, is never given to it.
//

import Combine
import Foundation
import URnetworkSdk

/// One time the person was asked to sign in to their own account.
struct TeamLinkAsk: Hashable {
    private let id = UUID()
}

@MainActor
final class TeamSignIn: ObservableObject {
    struct Source {
        let server: String
        let open: () -> TeamLogin?
    }

    /// What came of it that is no sign-in, for the person to read first.
    enum Notice: Equatable {
        /// an admin of the Team lets them in
        case waits(team: String)
        /// the work account couldn't be linked
        case failed(String)
    }

    /// A sign-in that waits for what comes of its link.
    private struct Own {
        let login: NetworkLogin
        let ends: (NetworkLogin?) -> Void
    }

    static let shared = TeamSignIn()

    @Published private(set) var screen = TeamLoginScreen()
    @Published private(set) var notice: Notice?
    /// the browser didn't open
    @Published private(set) var isPageFailed = false
    /// the person's own sign-in is with it
    @Published private(set) var isLinking = false
    /// The Team signed the person in, with no sign-in of their own that waits
    /// for it (`signedIn`): takeLogin has it, once.
    @Published private(set) var holdsLogin = false
    /// nil while the person isn't asked for a sign-in of their own
    private(set) var ask: TeamLinkAsk?

    private let holder: SidecarScreenHolder<Source, TeamLoginController>
    private let pages: TeamSignInPages
    private var changes: AnyCancellable?
    private var sourceId: AnyHashable?
    /// the last page that was opened
    private var openedId: Int64 = 0
    private var own: Own? {
        didSet { isLinking = own != nil }
    }
    /// what came before the controller was there
    private var address: String?
    private var returned: TeamSecret?

    /// `store` and `pages` are the Keychain and the system's browser; a test
    /// gives its own.
    init(store: TeamLoginStore? = nil, pages: TeamSignInPages? = nil) {
        let kept = TeamLoginKept(store: store ?? TeamLoginKeychain())
        self.pages = pages ?? TeamSignInBrowser()
        holder = SidecarScreenHolder { source in
            source.open().map { TeamLoginController($0, kept: kept, server: source.server) }
        }
        changes = holder.$screen.sink { [weak self] screen in
            MainActor.assumeIsolated {
                if let screen {
                    self?.changed(screen)
                }
            }
        }
    }

    /// The sign-in pages are there, on this api.
    func follow(_ api: SdkApi, server: String) {
        follow(Source(server: server, open: { SdkTeamLogin(api) }), id: ObjectIdentifier(api))
    }

    func follow(_ source: Source, id: AnyHashable) {
        if id != sourceId {
            forget()
            sourceId = id
        }
        holder.follow(source, id: id, isShown: true)
    }

    // MARK: what the person does

    /// They entered this address, and go on with it meanwhile.
    func look(_ address: String) {
        isPageFailed = false
        if let login = holder.controller?.login {
            login.look(address)
        } else {
            self.address = address
        }
    }

    func open() {
        isPageFailed = false
        holder.controller?.login.open()
    }

    /// They left the browser, or the question for their own account.
    func cancel() {
        pages.close()
        holder.controller?.login.cancel()
    }

    /// They read it.
    func closeNotice() {
        notice = nil
        if let own {
            settle(own, as: own.login)
        } else {
            holder.controller?.login.cancel()
        }
    }

    // MARK: the way back

    /// Whether `url` is the return of a sign-in through a Team, of any attempt.
    /// Nothing else in the app is given it.
    func take(_ url: URL) -> Bool {
        guard SdkIsTeamSignInReturnUrl(url.absoluteString), let returned = TeamSecret(url.absoluteString) else { return false }
        if let login = holder.controller?.login {
            login.take(returned: returned)
        } else {
            self.returned = returned
        }
        return true
    }

    /// The Team's sign-in, once.
    func takeLogin() -> NetworkLogin? {
        guard holdsLogin else { return nil }
        let byJwt = holder.controller?.login.takeByJwt()
        end()
        return byJwt.map { .existing($0.text) }
    }

    /// The person signed in to their own account on the sign-in pages, or made
    /// one there. `asked` is the ask that its page showed as they began. What
    /// to sign in with: the Team's sign-in where the two were linked, else
    /// theirs, and nil where theirs is no sign-in any more.
    func signedIn(_ login: NetworkLogin, asked: TeamLinkAsk?) async -> NetworkLogin? {
        guard let asked, asked == ask, own == nil,
              let teamLogin = holder.controller?.login, let byJwt = TeamSecret(login.jwt) else {
            end()
            return login
        }
        // the sign-in it was asked for with ended meanwhile, so the provider's
        // page comes once more
        let isAgain = !screen.asksForAccount
        let next = await withCheckedContinuation { continuation in
            own = Own(login: login) { continuation.resume(returning: $0) }
            teamLogin.link(byJwt)
            if isAgain {
                teamLogin.open()
            }
        }
        if next != nil {
            end()
        }
        return next
    }

    /// Nothing waits for it any more: the person signs in, or left the pages.
    func end() {
        holder.controller?.end()
        holder.follow(nil, id: nil, isShown: false)
        sourceId = nil
        forget()
    }

    // MARK: -

    private func changed(_ next: TeamLoginScreen) {
        let isAsked = next.takesOwnSignIn
        if isAsked, ask == nil || next.stateId != screen.stateId {
            ask = TeamLinkAsk()
        } else if !isAsked {
            ask = nil
        }
        if next.stateId != SdkTeamLoginDone {
            holdsLogin = false
        } else if screen.stateId != SdkTeamLoginDone {
            holdsLogin = own == nil
        }
        screen = next
        if let page = next.page, next.openId != openedId {
            openedId = next.openId
            browse(page, id: next.openId)
        }
        notice = notice(of: next)
        if let own {
            answer(own, next)
        }
        if let login = holder.controller?.login {
            // the return first: it is of the attempt that was kept
            if let returned {
                self.returned = nil
                login.take(returned: returned)
            }
            if let address {
                self.address = nil
                login.look(address)
            }
        }
    }

    private func notice(of screen: TeamLoginScreen) -> Notice? {
        switch screen.stateId {
        case SdkTeamLoginPending:
            return .waits(team: screen.networkName)
        case SdkTeamLoginFailed where own != nil && !screen.takesOwnSignIn:
            return screen.errorWords.map { .failed($0) }
        default:
            return nil
        }
    }

    /// What came of the link. While there is something to read, the person's
    /// own sign-in waits (closeNotice).
    private func answer(_ own: Own, _ screen: TeamLoginScreen) {
        switch screen.stateId {
        case SdkTeamLoginDone:
            let byJwt = holder.controller?.login.takeByJwt()
            settle(own, as: byJwt.map { .existing($0.text) } ?? own.login)
        case SdkTeamLoginFailed where screen.takesOwnSignIn:
            // theirs is no sign-in any more: they make another
            settle(own, as: nil)
        case SdkTeamLoginFailed where notice == nil, SdkTeamLoginNone, SdkTeamLoginOffered:
            settle(own, as: own.login)
        default:
            break
        }
    }

    private func settle(_ own: Own, as login: NetworkLogin?) {
        self.own = nil
        own.ends(login)
    }

    private func browse(_ page: TeamSecret, id: Int64) {
        guard let url = URL(string: page.text) else {
            isPageFailed = true
            cancel()
            return
        }
        pages.open(url) { [weak self] end in
            guard let self, self.openedId == id, self.screen.isInBrowser else { return }
            switch end {
            case .returned(let url):
                if !self.take(url) {
                    self.cancel()
                }
            case .left:
                self.cancel()
            case .failed:
                self.isPageFailed = true
                self.cancel()
            }
        }
    }

    /// What was shown, and what still came of it, was another sign-in's.
    private func forget() {
        pages.close()
        openedId = 0
        address = nil
        ask = nil
        notice = nil
        isPageFailed = false
        holdsLogin = false
        if screen != TeamLoginScreen() {
            screen = TeamLoginScreen()
        }
        if let own {
            settle(own, as: own.login)
        }
    }
}
