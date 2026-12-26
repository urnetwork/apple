//
//  TeamSignInBrowser.swift
//  URnetwork
//
//  Opens the page of a Team's provider in the system's browser, as the
//  Microsoft and X sign-ins open theirs (ApiBrowserSignIn): an authentication
//  session on iOS and in the Mac App Store build, whose page the app can't
//  read, and the default browser in the direct-download build, whose return
//  comes to NetworkApp.onOpenURL. Any Team chooses that page, so it is never
//  shown in a view of the app. No address of it is logged.
//

import AuthenticationServices
import Foundation

@MainActor
protocol TeamSignInPages: AnyObject {
    /// `ended` is called at most once, and never where the return comes to the
    /// app as a link.
    func open(_ page: URL, ended: @escaping @MainActor (TeamSignInPageEnd) -> Void)
    /// Takes the page away where the app can.
    func close()
}

enum TeamSignInPageEnd {
    case returned(URL)
    /// the person closed it
    case left
    /// it didn't open
    case failed
}

@MainActor
final class TeamSignInBrowser: NSObject, TeamSignInPages, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    /// the session holds its presentation provider weakly, and that the window
    private var window: ASPresentationAnchor?

    func open(_ page: URL, ended: @escaping @MainActor (TeamSignInPageEnd) -> Void) {
        close()
        // the provider's page is https alone (sdk team_login_view_controller.go)
        guard page.scheme?.lowercased() == "https" else {
            ended(.failed)
            return
        }
        #if os(macOS) && DIRECT_DOWNLOAD
        if !NSWorkspace.shared.open(page) {
            ended(.failed)
        }
        #else
        guard let window = SidecarFrontWindow.find() else {
            ended(.failed)
            return
        }
        self.window = window
        let session = ASWebAuthenticationSession(url: page, callbackURLScheme: Self.returnScheme) { url, error in
            let end = Self.end(url, error)
            Task { @MainActor in
                ended(end)
            }
        }
        session.presentationContextProvider = self
        self.session = session
        if !session.start() {
            close()
            ended(.failed)
        }
        #endif
    }

    func close() {
        session?.cancel()
        session = nil
        window = nil
    }

    nonisolated private static func end(_ url: URL?, _ error: Error?) -> TeamSignInPageEnd {
        if let url {
            return .returned(url)
        }
        return (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin ? .left : .failed
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window ?? ASPresentationAnchor()
    }

    /// The api returns every sign-in in a browser to the app's own scheme
    /// (sdk oauth_team.go).
    private static let returnScheme = "urnetwork"
}
