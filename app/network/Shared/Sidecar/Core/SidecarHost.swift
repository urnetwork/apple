//
//  SidecarHost.swift
//  URnetwork
//
//  The app's one connection to the sidecar, for every window. SidecarShell
//  says when there may be one and for whom; SidecarLifecycle opens, enrolls
//  and closes it. The screens open their view controllers on `ready`.
//

import Foundation
import URnetworkSdk

@MainActor
final class SidecarHost: ObservableObject {
    typealias Lifecycle = SidecarLifecycle<SdkSidecarRuntime>
    typealias Account = Lifecycle.Account

    /// The open Sidecar of this sign-in. `id` is another for each one, so
    /// what belongs to an earlier one is told apart.
    typealias Ready = Lifecycle.Ready

    @Published private(set) var state = SidecarHostState.off
    @Published private(set) var detail = SidecarHostDetail()
    @Published private(set) var ready: Ready?

    /// Each change of `ready`, before the Sidecar that was ready closes.
    var onReady: (Ready?) -> Void = { _ in }

    private let lifecycle: Lifecycle

    init(settings: SidecarHostSettings = .default()) {
        lifecycle = Lifecycle(
            runtime: SdkSidecarRuntime(settings: settings),
            settings: settings,
            post: { block in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated(block)
                }
            }
        )
        lifecycle.onChange = { [weak self] in
            self?.publish()
        }
    }

    func setAccount(_ account: Account?, isGateOpen: Bool) {
        lifecycle.setGateOpen(isGateOpen)
        lifecycle.setAccount(account)
    }

    func setForeground(_ foreground: Bool) {
        lifecycle.setForeground(foreground)
    }

    /// The person asked to try again what failed.
    func retry() {
        lifecycle.retry()
    }

    private func publish() {
        if state != lifecycle.state {
            state = lifecycle.state
        }
        if detail != lifecycle.detail {
            detail = lifecycle.detail
        }
        let next = lifecycle.ready
        if next?.id != ready?.id || next?.account.device !== ready?.account.device {
            let isOther = next?.id != ready?.id
            ready = next
            if isOther {
                onReady(next)
            }
        }
    }
}

extension SidecarLifecycle.Ready where Runtime == SdkSidecarRuntime {
    /// What a screen's view controller opens on.
    var sidecar: SdkSidecar { session.sidecar }
}
