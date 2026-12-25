//
//  SidecarEntry.swift
//  URnetwork
//
//  The pages that bring a device into its network: the first set-up, the page
//  of a device that waits to be let in, the ways back for one that lost its
//  keys, and the restore from an export. They open over the signed-in
//  window from every place that waits for the sidecar, and closing one leads
//  back there.
//

import SwiftUI

enum SidecarEntryPage: Equatable {
    /// the first set-up, and a recovery code on a device that is set up
    case setUp
    case waiting
    /// a device that lost its keys
    case lostKeys
    /// the way back to a device that is kept here: from the page of a device that
    /// waits, or to the one that a row in Storage names
    case takeBack(chosenId: String? = nil)
    /// asking a Team to let this device in, with the invitation, on the page of a
    /// device that waits
    case askTeam
    /// a storage from an export, on a device that holds none yet
    case restore
}

private struct SidecarEntryKey: EnvironmentKey {
    static let defaultValue: ((SidecarEntryPage) -> Void)? = nil
}

extension EnvironmentValues {
    /// Opens a page that brings this device into its network. Nil outside the
    /// signed-in window.
    var sidecarEnter: ((SidecarEntryPage) -> Void)? {
        get { self[SidecarEntryKey.self] }
        set { self[SidecarEntryKey.self] = newValue }
    }
}

/// Has the pages over the signed-in window, under its ways back to a new
/// sign-in (SidecarSignIn).
struct SidecarEntryHost: ViewModifier {
    @Environment(\.sidecarSignIn) private var signIn
    @State private var isShown = false
    /// stays while the sheet slides away
    @State private var page = SidecarEntryPage.setUp
    /// what waits for the sheet to be gone: the window can't ask over it
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        // read here, for the sheet to be drawn again with it
        let page = self.page
        content
            .environment(\.sidecarEnter) { page in
                self.page = page
                isShown = true
            }
            .signedInSheet(isPresented: $isShown, onDismiss: {
                let run = next
                next = nil
                run?()
            }) {
                NavigationStack {
                    switch page {
                    case .setUp:
                        SetUpView(close: close)
                    case .waiting:
                        WaitingView(close: close)
                    case .lostKeys:
                        LostKeysView(close: close)
                    case .takeBack(let chosenId):
                        TakeBackView(
                            chosenId: chosenId,
                            // Storage is under the sheet
                            back: { if chosenId == nil { self.page = .waiting } else { close() } },
                            close: close
                        )
                    case .askTeam:
                        TeamAskView(back: { self.page = .waiting }, close: close)
                    case .restore:
                        RestoreView(back: { self.page = .setUp }, close: close)
                    }
                }
                // from the one to the other, in the sheet that is open
                .environment(\.sidecarEnter) { self.page = $0 }
                .environment(\.sidecarSignIn, signIn.map { signIn in
                    SidecarSignIn(
                        addSignIn: { leave(for: signIn.addSignIn) },
                        signOut: { leave(for: signIn.signOut) }
                    )
                })
                #if os(macOS)
                .frame(minWidth: 400, idealWidth: TabletLayout.contentWidth, minHeight: 480)
                #endif
            }
    }

    private func close() {
        isShown = false
    }

    private func leave(for next: @escaping () -> Void) {
        self.next = next
        close()
    }
}
