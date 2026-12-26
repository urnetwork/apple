//
//  SignedInPresentation.swift
//  URnetwork
//
//  Sheets and full-screen covers of the signed-in screens (MainView and the
//  views under it) whose content reads the screens' environment objects.
//
//  SwiftUI normally hands a presentation the presenter's environment, but the
//  iOS app running on a Mac presented without it: TestFlight crash feedback
//  had EnvironmentObject.error() in SheetBridge.present, at launch, for
//  IntroductionView in MainTabView's full-screen cover (builds 2026.8.19 and
//  2026.9.4) and for UpgradeSubscriptionSheet's SubscriptionBalanceViewModel
//  in ConnectView's sheet (build 2026.10.1). Those sites passed on only the
//  theme manager.
//
//  A signed-in presentation reads every object the signed-in screens are
//  given from the presenter's environment, where NetworkApp's window,
//  ContentView and MainView put them, and hands each of them to the content
//  explicitly, so any view in it, and any presentation it makes in turn, can
//  read any of them. Only a view under MainView may present this way: the
//  objects are read from the presenter as the presentation opens, and one it
//  lacks fails there, as it would have in the content.
//

import SwiftUI

extension View {

    /// Presents a sheet as sheetOffTheFold does, with the signed-in screens'
    /// environment objects handed to its content (see the file header).
    func signedInSheet<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(SignedInPresentation(
            fullScreen: false,
            isPresented: isPresented,
            onDismiss: onDismiss,
            presented: content
        ))
    }

    #if os(iOS)
    /// Presents a full-screen cover as fullScreenCover does, with the
    /// signed-in screens' environment objects handed to its content (see the
    /// file header).
    func signedInFullScreenCover<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(SignedInPresentation(
            fullScreen: true,
            isPresented: isPresented,
            onDismiss: onDismiss,
            presented: content
        ))
    }
    #endif
}

/// The presentation, which holds the presenter's objects and hands them on.
/// `fullScreen` is fixed per site: a cover on iOS, else a sheet. Its members
/// are not private, so its memberwise initializer stays reachable from the
/// View extension above.
private struct SignedInPresentation<Presented: View>: ViewModifier {

    let fullScreen: Bool
    let isPresented: Binding<Bool>
    let onDismiss: (() -> Void)?
    let presented: () -> Presented

    // NetworkApp's window
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectViewModel: ConnectViewModel
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject var sidecarShell: SidecarShell
    @EnvironmentObject var sidecarHost: SidecarHost
    // ContentView
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel
    // MainView: the plan and the purchase
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
    @EnvironmentObject var proCelebration: ProCelebrationState
    #if DIRECT_DOWNLOAD
    @EnvironmentObject var cryptoInvoiceStore: CryptoInvoiceStore
    #endif
    /// the compute plans' sheets, a value of the environment
    @Environment(\.computePlans) var computePlans

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if fullScreen {
            content.fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
                handedOn(presented(), theme: themeManager)
            }
        } else {
            content.sheetOffTheFold(isPresented: isPresented, onDismiss: onDismiss) {
                handedOn(presented(), theme: ThemeManager.sheet)
            }
        }
        #else
        content.sheetOffTheFold(isPresented: isPresented, onDismiss: onDismiss) {
            handedOn(presented(), theme: ThemeManager.sheet)
        }
        #endif
    }

    /// `view` with every object explicitly in its environment, `theme` for
    /// the theme manager: a sheet's (ThemeManager.sheet) or the cover's
    /// presenter's.
    @ViewBuilder
    private func handedOn<V: View>(_ view: V, theme: ThemeManager) -> some View {
        #if DIRECT_DOWNLOAD
        view
            .environmentObject(theme)
            .environmentObject(deviceManager)
            .environmentObject(connectViewModel)
            .environmentObject(deepLinkRouter)
            .environmentObject(sidecarShell)
            .environmentObject(sidecarHost)
            .environment(\.computePlans, computePlans)
            .environmentObject(snackbarManager)
            .environmentObject(connectWalletProviderViewModel)
            .environmentObject(subscriptionBalanceViewModel)
            .environmentObject(subscriptionManager)
            .environmentObject(stripeSubscriptionStore)
            .environmentObject(proCelebration)
            .environmentObject(cryptoInvoiceStore)
        #else
        view
            .environmentObject(theme)
            .environmentObject(deviceManager)
            .environmentObject(connectViewModel)
            .environmentObject(deepLinkRouter)
            .environmentObject(sidecarShell)
            .environmentObject(sidecarHost)
            .environment(\.computePlans, computePlans)
            .environmentObject(snackbarManager)
            .environmentObject(connectWalletProviderViewModel)
            .environmentObject(subscriptionBalanceViewModel)
            .environmentObject(subscriptionManager)
            .environmentObject(stripeSubscriptionStore)
            .environmentObject(proCelebration)
        #endif
    }
}
