//
//  SidecarPersonPage.swift
//  URnetwork
//
//  Account › Account, while the sidecar's tabs show: the person's own pages,
//  which and in what order the sdk says (SidecarAccountListScreen.pages).
//

import SwiftUI

struct SidecarPersonPage: View {
    @EnvironmentObject private var sidecarShell: SidecarShell

    let urApiService: UrApiServiceProtocol
    let open: (AccountNavigationPath) -> Void

    var body: some View {
        SidecarPersonPageRows(list: sidecarShell.accountList, urApiService: urApiService, open: open)
    }
}

private struct SidecarPersonPageRows: View {
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @State private var isPresentedCreateAccount = false

    @ObservedObject var list: SidecarAccountList
    let urApiService: UrApiServiceProtocol
    let open: (AccountNavigationPath) -> Void

    var body: some View {
        KitScreen(title: SidecarAccountRow.account.title) {
            KitSection {
                KitRows(rows: pages) { row in
                    if let known = SidecarAccountRow(rawValue: row.id) {
                        KitRow(title: known.title, end: .go(), isEnabled: row.isEnabled) {
                            // a guest makes an account before these open
                            if isGuest && known.needsAccount {
                                isPresentedCreateAccount = true
                            } else {
                                open(known.page)
                            }
                        }
                        .accessibilityIdentifier(known.accessibilityIdentifier)
                    }
                }
            }
        }
        .asksForAccount($isPresentedCreateAccount, urApiService: urApiService)
    }

    /// A row this build doesn't know has no page to open, and is left out.
    private var pages: [SidecarAccountListScreen.Row] {
        (list.screen?.pages ?? []).filter { SidecarAccountRow(rawValue: $0.id) != nil }
    }

    private var isGuest: Bool {
        GuestAccount.isGuest(
            guestModeClaim: deviceManager.parsedJwt?.guestMode,
            serverGuest: subscriptionBalanceViewModel.isGuest
        )
    }
}

extension View {
    /// The sheet a guest makes an account in, which keeps the network, its
    /// plan and its balance.
    func asksForAccount(_ isPresented: Binding<Bool>, urApiService: UrApiServiceProtocol) -> some View {
        signedInSheet(isPresented: isPresented) {
            GuestConversionSheet(urApiService: urApiService)
                #if os(macOS)
                .frame(minWidth: KitSpace.dialogWide, minHeight: 620)
                #endif
        }
    }
}
