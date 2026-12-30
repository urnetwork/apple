//
//  UnsavedSeedphraseSheet.swift
//  URnetwork
//

import SwiftUI

/// A new recovery phrase over the sign-in page, where its network was signed
/// out before the person had saved it. The one that they wrote down ended as
/// this one was made, so nothing else signs in to the account again.
struct UnsavedSeedphraseSheet: ViewModifier {

    /// the window shows the sign-in page: Settings shows a network its own
    let isSignInPage: Bool

    @ObservedObject private var changes: SeedphraseChanges

    init(isSignInPage: Bool) {
        self.isSignInPage = isSignInPage
        self.changes = SeedphraseChanges.shared
    }

    func body(content: Content) -> some View {
        content
            .sheetOffTheFold(item: Binding(
                get: { isSignInPage ? changes.onSignInPage : nil },
                // its own button ends it, which says that the phrase is saved
                set: { _ in }
            )) { change in
                SeedphraseDisplayView(
                    seedphrase: change.phrase ?? "",
                    onConfirmed: { _ in change.saved() }
                )
                .environmentObject(ThemeManager.sheet)
                // the phrase is shown once
                .sheetHeld(true)
            }
    }
}
