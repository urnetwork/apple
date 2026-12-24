//
//  SwitchNetwork.swift
//  URnetwork
//
//  Leaving for another of the person's networks, which only the window can do:
//  it signs this one out and that one in (ContentView).
//

import SwiftUI

struct SwitchNetworkAction {
    let run: (_ byJwt: TeamSecret, _ stays: @escaping () -> Void) -> Void

    /// `byJwt` is the other network's sign-in, as the server gave it. `stays`
    /// runs when the person stays in this one, as asked what a sign-out takes.
    func callAsFunction(to byJwt: TeamSecret, stays: @escaping () -> Void) {
        run(byJwt, stays)
    }
}

private struct SwitchNetworkKey: EnvironmentKey {
    static let defaultValue: SwitchNetworkAction? = nil
}

extension EnvironmentValues {
    /// Nil where no network can be left, such as a preview.
    var switchNetwork: SwitchNetworkAction? {
        get { self[SwitchNetworkKey.self] }
        set { self[SwitchNetworkKey.self] = newValue }
    }
}
