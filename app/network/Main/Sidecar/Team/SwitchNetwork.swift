//
//  SwitchNetwork.swift
//  URnetwork
//
//  Leaving for another of the person's networks, which only the window can do:
//  it signs this one out and that one in (ContentView).
//

import SwiftUI

struct SwitchNetworkAction {
    let run: (TeamSecret) -> Void

    /// `byJwt` is the other network's sign-in, as the server gave it.
    func callAsFunction(to byJwt: TeamSecret) {
        run(byJwt)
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
