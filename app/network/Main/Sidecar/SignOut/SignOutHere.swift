//
//  SignOutHere.swift
//  URnetwork
//
//  Account's Sign out for a page that isn't Account, which only the window can
//  do (ContentView).
//

import SwiftUI

struct SignOutHereAction {
    let run: (_ isKeyWarned: Bool) -> Void

    /// `isKeyWarned` where the page itself said that the payout key isn't
    /// saved.
    func callAsFunction(isKeyWarned: Bool) {
        run(isKeyWarned)
    }
}

private struct SignOutHereKey: EnvironmentKey {
    static let defaultValue: SignOutHereAction? = nil
}

extension EnvironmentValues {
    /// Nil where nobody can sign out, such as a preview.
    var signOutHere: SignOutHereAction? {
        get { self[SignOutHereKey.self] }
        set { self[SignOutHereKey.self] = newValue }
    }
}
