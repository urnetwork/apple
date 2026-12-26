import Foundation
import URnetworkSdk

/// A displayed login flow belongs to one space/session assignment, even when
/// a replacement has the same hostname or credential bytes.
final class NetworkLoginOrigin: Sendable {
    let id = UUID()
}

/// Captured before the first producer await, then carried through registration
/// and UI delivery. Starting a pending request does not retire serving auth.
@MainActor
final class NetworkLoginRequest {
    let id = UUID()
    let origin: NetworkLoginOrigin
    let networkSpace: SdkNetworkSpace
    let api: SdkApi
    weak var manager: DeviceManager?
    /// The question for the person's own account that its page showed as it
    /// began (TeamSignIn), nil for none: such a sign-in is linked to nothing.
    var teamLink: TeamLinkAsk?
    var accepted = false
    var registrationStarted = false

    init(origin: NetworkLoginOrigin, networkSpace: SdkNetworkSpace, api: SdkApi, manager: DeviceManager) {
        self.origin = origin
        self.networkSpace = networkSpace
        self.api = api
        self.manager = manager
    }

    var isCurrent: Bool { manager?.isCurrentNetworkLoginRequest(self) == true }

    /// A UI/API continuation may apply effects only to its originating request.
    @discardableResult
    func publish(_ work: () -> Void) -> Bool {
        guard isCurrent else { return false }
        work()
        return true
    }
}

/// Why a sign-in can't start (DeviceManager.networkLoginRefusal). Every
/// sign-in screen starts through NetworkLoginContext, which says it, so a tap
/// that can't start a sign-in never looks like nothing happened.
enum NetworkLoginRefusal: Equatable {
    /// a sign-out is still finishing its cleanup
    case signingOut
    /// the screen's sign-in flow was replaced (an accepted sign-in, another
    /// network space, a sign-out); its replacement is on the way
    case retired
    /// no network space or api to sign in with
    case unavailable

    var message: String {
        switch self {
        case .signingOut:
            return String(localized: "Signing out…") + " " + String(localized: "Please try again.")
        case .retired, .unavailable:
            return String(localized: "There was an error logging in")
        }
    }
}

/// Retained by one login view hierarchy. Old views cannot mint a new request
/// after space replacement, logout, quit or an accepted explicit login. A
/// sign-in that can't start reports why to `refused`.
@MainActor
final class NetworkLoginContext {
    private weak var manager: DeviceManager?
    let origin: NetworkLoginOrigin
    private let teamLink: @MainActor () -> TeamLinkAsk?
    private let failed: @MainActor (Error) -> Void
    private let refused: @MainActor (NetworkLoginRefusal) -> Void

    /// `teamLink` is what the pages ask the person's own sign-in for now, and
    /// `failed` hears why the server refused one.
    init(
        manager: DeviceManager,
        origin: NetworkLoginOrigin,
        teamLink: @escaping @MainActor () -> TeamLinkAsk? = { nil },
        failed: @escaping @MainActor (Error) -> Void = { _ in },
        refused: @escaping @MainActor (NetworkLoginRefusal) -> Void = { _ in }
    ) {
        self.manager = manager
        self.origin = origin
        self.teamLink = teamLink
        self.failed = failed
        self.refused = refused
    }

    /// A page's own sign-in failed; the page says why itself.
    func fail(_ error: Error) { failed(error) }

    func begin() -> NetworkLoginRequest? {
        guard let manager else {
            refused(.unavailable)
            return nil
        }
        if let request = manager.beginNetworkLoginRequest(origin: origin) {
            request.teamLink = teamLink()
            return request
        }
        refused(manager.networkLoginRefusal(origin: origin) ?? .unavailable)
        return nil
    }
}

/// A provider callback admits its original request before queueing work. The
/// queued delivery checks the same request again; it never reads a later slot.
@MainActor
final class NetworkLoginCallback<Value> {
    let request: NetworkLoginRequest
    private var delivered = false

    init(request: NetworkLoginRequest) { self.request = request }

    @discardableResult
    func receive(
        _ value: Value,
        enqueue: (@escaping @MainActor () async -> Void) -> Void = { work in Task { await work() } },
        handle: @escaping @MainActor (Value, NetworkLoginRequest) async -> Void
    ) -> Bool {
        guard !delivered, request.isCurrent else { return false }
        delivered = true
        let request = request
        enqueue {
            guard request.isCurrent else { return }
            await handle(value, request)
        }
        return true
    }
}
