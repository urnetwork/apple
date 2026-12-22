//
//  SidecarHost.swift
//  URnetwork
//
//  The app's one connection to the sidecar, for every window. SidecarShell
//  says when there may be one and for whom. A phone runs the core in the app
//  (SidecarLifecycle), and a Mac in ur daemon (SidecarDaemonConnection). The
//  screens open their view controllers on `ready`.
//

import Foundation
import URnetworkSdk

@MainActor
final class SidecarHost: ObservableObject {
    #if os(macOS)
    typealias Connection = SidecarDaemonConnection<SdkSidecarDaemonSession>
    #else
    typealias Connection = SidecarLifecycle<SdkSidecarRuntime>
    #endif
    typealias Account = Connection.Account

    /// The open Sidecar of this sign-in. `id` is another for each one, so
    /// what belongs to an earlier one is told apart.
    typealias Ready = Connection.Ready

    @Published private(set) var state = SidecarHostState.off
    @Published private(set) var ready: Ready?

    /// Each change of `ready`, before the Sidecar that was ready closes.
    var onReady: (Ready?) -> Void = { _ in }

    private let connection: Connection

    init() {
        let post: (@escaping @MainActor () -> Void) -> Void = { block in
            DispatchQueue.main.async {
                MainActor.assumeIsolated(block)
            }
        }
        #if os(macOS)
        connection = Connection(open: { SdkSidecarDaemonSession(account: $0, onChange: $1) }, post: post)
        #else
        connection = Connection(runtime: SdkSidecarRuntime(), post: post)
        #endif
        connection.onChange = { [weak self] in
            self?.publish()
        }
    }

    func setAccount(_ account: Account?, isGateOpen: Bool) {
        connection.setGateOpen(isGateOpen)
        connection.setAccount(account)
    }

    func setForeground(_ foreground: Bool) {
        connection.setForeground(foreground)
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

    /// What a screen opens on now, nil while there is no Sidecar.
    var source: SidecarSource? {
        guard let ready, let api = ready.account.device.getNetworkSpace()?.getApi() else { return nil }
        return SidecarSource(sidecar: ready.sidecar, api: api)
    }

    private func publish() {
        if state != connection.state {
            state = connection.state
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

#if os(iOS)
extension SidecarLifecycle.Ready where Runtime == SdkSidecarRuntime {
    var sidecar: SdkSidecar { session.sidecar }
}
#endif

/// What a screen's view controller opens on.
struct SidecarSource {
    let sidecar: SdkSidecar
    /// the network space's, which holds the sign-in a member's data is bound
    /// to: the sdk's openers that take an api take this one
    let api: SdkApi
}
