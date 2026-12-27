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
    /// this device's files into the network's storage, which opens by itself
    /// once
    case storageJoin
}

private struct SidecarEntryKey: EnvironmentKey {
    static let defaultValue: ((SidecarEntryPage) -> Void)? = nil
}

private struct SidecarEntryShownKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// One of these pages shows over the window.
    var isSidecarEntryShown: Bool {
        get { self[SidecarEntryShownKey.self] }
        set { self[SidecarEntryShownKey.self] = newValue }
    }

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
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var sidecarShell: SidecarShell
    @State private var isShown = false
    /// another of these pages led to the one that shows
    @State private var isFromPage = false
    /// stays while the sheet slides away
    @State private var page = SidecarEntryPage.setUp
    /// what waits for the sheet to be gone: the window can't ask over it
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        // read here, for the sheet to be drawn again with it
        let page = self.page
        let isFromPage = self.isFromPage
        content
            .environment(\.sidecarEnter, enter)
            .environment(\.isSidecarEntryShown, isShown)
            // whoever joined a Team and went to it asks to be let in there, with
            // the invitation they joined with
            .onAppear(perform: askOnceJoined)
            .kitOnChange(of: networkSignIn) { _ in askOnceJoined() }
            .onAppear(perform: joinStorageOnce)
            .kitOnChange(of: sidecarShell.screen.opensStorageJoin) { _ in joinStorageOnce() }
            .signedInSheet(isPresented: $isShown, onDismiss: {
                let run = next
                next = nil
                run?()
                // the one that was just closed doesn't come back by itself
                if run == nil, page != .storageJoin {
                    joinStorageOnce()
                }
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
                        TeamAskView(back: isFromPage ? { self.page = .waiting } : nil, close: close)
                    case .restore:
                        RestoreView(back: { self.page = .setUp }, close: close)
                    case .storageJoin:
                        StorageJoinView(onLeave: close)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(String(localized: "Close"), action: close)
                                }
                            }
                    }
                }
                // from the one to the other, in the sheet that is open
                .environment(\.sidecarEnter) { page in
                    self.isFromPage = true
                    self.page = page
                }
                .environment(\.sidecarSignIn, signIn.map { signIn in
                    SidecarSignIn(
                        addSignIn: { leave(for: signIn.addSignIn) },
                        signOut: { leave(for: signIn.signOut) },
                        openTeamPlan: { leave(for: signIn.openTeamPlan) }
                    )
                })
                #if os(macOS)
                .frame(minWidth: 400, idealWidth: TabletLayout.contentWidth, minHeight: 480)
                #endif
            }
    }

    private func enter(_ page: SidecarEntryPage) {
        isFromPage = false
        self.page = page
        isShown = true
    }

    /// Who is signed in, and to which network; nil until it was read, in the
    /// background after a sign-in.
    private var networkSignIn: TeamInvitationHeld.SignIn? {
        let jwt = deviceManager.parsedJwt
        return TeamInvitationHeld.SignIn(networkId: jwt?.networkId?.idStr, userId: jwt?.userId?.idStr)
    }

    /// Its controller, once it started, ends the sdk's wish for it.
    private func joinStorageOnce() {
        if !isShown, sidecarShell.screen.opensStorageJoin {
            enter(.storageJoin)
        }
    }

    private func askOnceJoined() {
        if !isShown, TeamInvitationHeld.shared.shows(for: networkSignIn) {
            enter(.askTeam)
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
