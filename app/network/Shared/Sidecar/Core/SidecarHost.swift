//
//  SidecarHost.swift
//  URnetwork
//
//  The app's one connection to the sidecar, for every window. SidecarShell
//  says when there may be one and for whom. A phone runs the core in the app
//  (SidecarPhoneConnection), and a Mac in ur daemon (SidecarDaemonConnection). The
//  screens open their view controllers on `ready`.
//

import Foundation
import Network
import URnetworkSdk

@MainActor
final class SidecarHost: ObservableObject {
    #if os(macOS)
    typealias Connection = SidecarDaemonConnection<SdkSidecarDaemonSession>
    #else
    typealias Connection = SidecarPhoneConnection
    #endif
    typealias Account = Connection.Account

    /// The open Sidecar of this sign-in. `id` is another for each one, so
    /// what belongs to an earlier one is told apart.
    typealias Ready = Connection.Ready

    @Published private(set) var state = SidecarHostState.off
    @Published private(set) var ready: Ready?
    /// The open Sidecar of this sign-in, whether or not it is in its network
    /// yet: for the pages that bring it in. A Mac's is `ready`.
    @Published private(set) var opened: Ready?
    /// for Support's form
    @Published private(set) var help = SidecarHelp()
    /// a Mac's alone
    @Published private(set) var background = SidecarBackground()
    /// who the shell is open for, with or without a sidecar
    @Published private var account: Account?

    /// Each change of `ready`: on a Mac before the Sidecar that was ready
    /// closes, on a phone once the sdk's host has let go of it.
    var onReady: (Ready?) -> Void = { _ in }

    /// The person's Sign out, which leaves the network first. A Mac's sidecar
    /// is ur's, and stays as it is.
    private(set) lazy var signOut = SidecarSignOut { [weak self] in
        #if os(iOS)
        return self?.connection.openSignOut()
        #else
        return nil
        #endif
    }
    /// the sign-in now, whether or not the shell is open for it
    private weak var signedInDevice: SdkDeviceRemote?

    private let connection: Connection

    #if os(macOS)
    /// the Mac's own interfaces: a tunnel over none of them reaches nothing
    private let pathMonitor = NWPathMonitor(prohibitedInterfaceTypes: [.loopback, .other])
    private var isPathWatched = false
    #endif

    init() {
        #if os(macOS)
        connection = Connection(
            open: { SdkSidecarDaemonSession(account: $0, onChange: $1) },
            post: { block in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated(block)
                }
            }
        )
        #else
        connection = Connection()
        #endif
        connection.onChange = { [weak self] in
            self?.publish()
        }
    }

    /// The sign-in, nil signed out, and whether `shell`, the sdk's, is open
    /// for it.
    func setAccount(_ account: Account?, isGateOpen: Bool, shell: SdkSidecarShellViewController?) {
        if signedInDevice !== account?.device {
            signedInDevice = account?.device
            // it was another one's question
            signOut.forget()
        }
        let open = isGateOpen ? account : nil
        if self.account?.device !== open?.device {
            self.account = open
        }
        #if os(macOS)
        if isGateOpen {
            watchPath()
        }
        connection.setGateOpen(isGateOpen)
        connection.setAccount(account)
        #else
        connection.setAccount(account, isGateOpen: isGateOpen, shell: shell)
        #endif
    }

    /// The credential changed, or its account asks for a new sign-in. A Mac's
    /// connection reads it from the api it opened on.
    func signInChanged() {
        #if os(iOS)
        connection.signInChanged()
        #endif
    }

    /// The language the app shows its words in, for the texts the sdk has in
    /// several (BCP 47). iOS and macOS start the app again when it changes.
    nonisolated static var languageTag: String {
        Bundle.main.preferredLocalizations.first ?? ""
    }

    func setForeground(_ foreground: Bool) {
        connection.setForeground(foreground)
    }

    /// Whether a tuning runs in this app: an iPhone then gets longer to finish
    /// as the person leaves.
    func setTuning(_ isRunning: Bool) {
        #if os(iOS)
        connection.isTuning = isRunning
        #endif
    }

    /// The button the person pressed, which `state` offered.
    func perform(_ action: SidecarHostAction) {
        #if os(macOS)
        connection.perform(action)
        #else
        if action == .retry {
            connection.retry()
        }
        #endif
    }

    #if os(macOS)
    /// "Keep running in the background", as the person pressed it.
    func setBackground(_ on: Bool) {
        connection.setBackground(on)
    }

    private func watchPath() {
        guard !isPathWatched else { return }
        isPathWatched = true
        // the first path comes at once, then each change of it
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let isOffline = path.status == .unsatisfied
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.connection.setOffline(isOffline)
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "network.ur.sidecar.path", qos: .utility))
    }
    #endif

    /// There is no Sidecar and none is on its way: SidecarHostStateView says why.
    var isOff: Bool { ready == nil && !state.isWorking }

    /// What a screen opens on now, nil while there is no Sidecar.
    var source: SidecarSource? { ready.flatMap(Self.source(of:)) }

    /// Signing out asks what goes with this device, which is in its network. A
    /// Mac's app asks nothing: the service on it stays in the network.
    var asksAtSignOut: Bool {
        #if os(iOS)
        return ready != nil
        #else
        return false
        #endif
    }

    /// What the pages open on that bring a device into its network.
    var openedSource: SidecarSource? { opened.flatMap(Self.source(of:)) }

    private static func source(of ready: Ready) -> SidecarSource? {
        guard let api = ready.account.device.getNetworkSpace()?.getApi() else { return nil }
        return SidecarSource(sidecar: ready.sidecar, api: api)
    }

    /// Returns once the sidecar goes on, for what follows a moment outside the
    /// app such as the device's own lock; after a few seconds at the latest.
    func waitOutPause() async {
        for _ in 0..<50 where state == .paused {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// What a screen that needs no sidecar opens on, nil signed out.
    var signIn: (api: SdkApi, id: AnyHashable)? {
        guard let account, let api = account.device.getNetworkSpace()?.getApi() else { return nil }
        return (api, AnyHashable(ObjectIdentifier(account.device)))
    }

    private func publish() {
        if state != connection.state {
            state = connection.state
        }
        if help != connection.help {
            help = connection.help
        }
        #if os(macOS)
        if background != connection.background {
            background = connection.background
        }
        #endif
        #if os(macOS)
        let nextOpened = connection.ready
        #else
        let nextOpened = connection.opened
        #endif
        if nextOpened?.id != opened?.id || nextOpened?.account.device !== opened?.account.device {
            opened = nextOpened
        }
        let next = connection.ready
        if next?.id != ready?.id || next?.account.device !== ready?.account.device {
            let isOther = next?.id != ready?.id
            ready = next
            if isOther {
                onReady(next)
            }
        }
    }
}

/// What a screen's view controller opens on.
struct SidecarSource {
    let sidecar: SdkSidecar
    /// the network space's, which holds the sign-in a member's data is bound
    /// to: the sdk's openers that take an api take this one
    let api: SdkApi
}
