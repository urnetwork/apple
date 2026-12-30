//
//  ContentView.swift
//  network
//
//  Created by brien on 11/18/24.
//

import SwiftUI
import URnetworkSdk
import GoogleSignIn

// A tiny acceptance-only value that remains explicit in the accessibility
// tree. macOS can expose a clipped Text by identifier while leaving its
// inferred label empty, so neither the label nor value may rely on inference.
struct AcceptanceMarker: View {
    let identifier: String
    let value: String

    var body: some View {
        Text(value)
            .font(.system(size: 1))
            .frame(width: 1, height: 1)
            .clipped()
            .opacity(0.01)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(Text(value))
            .accessibilityValue(Text(value))
    }
}

struct ContentView: View {
    
    @StateObject var viewModel = ViewModel()
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectViewModel: ConnectViewModel
    // the signed-in account's earnings session, which every window shares
    @EnvironmentObject var earningsSessions: EarningsSessions
    @EnvironmentObject var sidecarHost: SidecarHost
    @StateObject private var snackbarManager = UrSnackbarManager()
    @StateObject private var connectWalletProviderViewModel = ConnectWalletProviderViewModel()
    @ObservedObject private var insufficientBalanceNoticePosts = InsufficientBalanceNoticePosts.shared
    
    @State private var opacity: Double = 0.0
    @State private var updatePathWorkItem: DispatchWorkItem?
    
    @EnvironmentObject var themeManager: ThemeManager
    
    @State var welcomeAnimationComplete: Bool = true
    @State var introductionComplete: Bool = true

    // a sign-in the network's client limit refused: the notice, then the
    // device list, where a removal runs the sign-in again
    @State private var signInDeviceLimit: SignInDeviceLimit? = nil
    @State private var signInManageDevices: SignInDeviceLimit? = nil
    // why the last retry of that sign-in failed, above the list
    @State private var signInRetryMessage: String? = nil
    #if os(macOS)
    // the sign-in to the account beside the device that stays signed in
    @State private var accountSignIn: AccountSignInAttempt? = nil
    // the sign-in pages in that sheet read it
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    #endif
    // the way to another of the person's networks, from the sign-out of this
    // one to the sign-in there
    @State private var isSwitchingNetwork = false
    
    var body: some View {
        ZStack {
            
            if deviceManager.storedAuthenticationStartupState == .retryableFailure {
                VStack(spacing: KitSpace.l) {
                    Text("Couldn't restore your session")
                        .font(Theme.standard.bodyBoldFont)
                    Text("Try again to continue.")
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        deviceManager.retryStoredAuthenticationStartup()
                    }
                }
                .padding(KitSpace.l)
            } else if deviceManager.storedAuthenticationStartupState == .loading {
                KitSpinner(label: Text("Loading..."))
            } else if let api = deviceManager.api {
                
                switch viewModel.contentViewPath {
                    
                case .uninitialized:
                    KitSpinner()
                case .authenticate where isSwitchingNetwork:
                    KitSpinner(label: Text(sidecarText("team_network_switch")))
                        .opacity(opacity)
                case .authenticate:
                    // an account or a Team that is gone, with something of it
                    // still here, comes before the next sign-in
                    DeletedNetworkFirst {
                        LoginNavigationView(
                            api: api,
                            loginOrigin: deviceManager.networkLoginOrigin,
                            handleSuccess: handleSuccessWithJwt
                        )
                        .id(deviceManager.networkLoginOrigin.id)
                    }
                    .opacity(opacity)

                case .main:
                    if let device = deviceManager.device,
                       // the device's claims and won lines, the app's: every
                       // window draws the one session
                       let earningsSession = earningsSessions.session(for: device),
                       deviceManager.vpnManager != nil
                        || deviceManager.startupMode == .hardwareNoVPN {
                        
                        let networkId = deviceManager.parsedJwt?.networkId
                        
                        MainView(
                            api: api,
                            device: device,
                            earningsSession: earningsSession,
                            logout: { signOut(.signOut) },
                            signOutOfApp: { signOut(.signInAgain) },
                            welcomeAnimationComplete: $welcomeAnimationComplete,
                            networkId: networkId,
                            introductionComplete: $introductionComplete,
                            isPro: deviceManager.isPro,
                            subscriptionPlanLoaded: { serverIsPro in
                                deviceManager.subscriptionBalanceLoaded(serverIsPro: serverIsPro)
                            },
                            subscriptionPlanFailed: {
                                deviceManager.subscriptionBalanceFailed()
                            }
                        )
                        // a device that replaces the signed-in one with no
                        // sign-out between gets the main screens anew, on its
                        // own session: none of the screens keeps the one
                        // before, which its sign-in ended
                        .id(ObjectIdentifier(earningsSession))
                        .opacity(opacity)
                        .environment(\.switchNetwork, SwitchNetworkAction { switchNetwork(to: $0, stays: $1) })
                        .environment(\.signOutHere, SignOutHereAction { signOut(.signOut, isKeyWarned: $0) })
                        #if os(macOS)
                        .environment(\.signInToAccount, AccountSignInAction { accountSignIn = AccountSignInAttempt(kept: $0) })
                        #endif

                    } else {
                        KitSpinner(label: Text("Loading..."))
                    }
                    
                }
                
            } else {
                KitSpinner()
            }
            
            UrSnackBar(message: snackbarManager.message, isVisible: snackbarManager.isVisible, onTap: snackbarManager.dismiss)
                .padding(.bottom, 50)
                // one pane while a fold divides the window (apple/DUO.md item 11)
                .overlayOffTheFold()

            // Present only in acceptance builds.  XCUITest asserts this
            // compile-time marker before touching credentials, which prevents
            // a stale installed app from masquerading as the local build.
            if let acceptanceBuildID {
                AcceptanceMarker(
                    identifier: "acceptance.build.id",
                    value: acceptanceBuildID
                )
                AcceptanceMarker(
                    identifier: "acceptance.environment",
                    value: NetworkConfig.officialEnvName
                )
                if let networkID = deviceManager.parsedJwt?.networkId?.idStr {
                    AcceptanceMarker(
                        identifier: "acceptance.network.id",
                        value: networkID
                    )
                }
                if let clientID = deviceManager.device?.getClientId()?.idStr {
                    AcceptanceMarker(
                        identifier: "acceptance.client.id",
                        value: clientID
                    )
                }
                AcceptanceMarker(
                    identifier: "acceptance.insufficientBalance.notifications",
                    value: "\(insufficientBalanceNoticePosts.count)"
                )
            }

            #if DEBUG && URNETWORK_HARDWARE_UI_TESTING && os(iOS)
            if deviceManager.startupMode == .hardwareNoVPN {
                AcceptanceMarker(
                    identifier: "hardware.startup.no-vpn.active",
                    value: "ready"
                )
                AcceptanceMarker(
                    identifier: "hardware.startup.device-initializer-invocation-count",
                    value: "\(deviceManager.startupInitializationInvocationCount)"
                )
                AcceptanceMarker(
                    identifier: "hardware.startup.vpn-manager-invocation-count",
                    value: "\(deviceManager.vpnManagerInitializationInvocationCount)"
                )
            }
            #endif
            
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(BittensorKeySignOutAlert())
        // the account's sign-in needs signing in again while this device
        // stays signed in and connected (AccountSignInNotice): the main
        // screens say so until the user dismisses it; the next sign-in or
        // sign-out clears it
        .alert(
            deviceManager.accountSignInNotice?.message ?? "",
            isPresented: Binding(
                get: { deviceManager.accountSignInNotice != nil && viewModel.contentViewPath == .main },
                set: { presented in
                    if !presented {
                        deviceManager.dismissAccountSignInNotice()
                    }
                }
            ),
            presenting: deviceManager.accountSignInNotice
        ) { _ in
            #if os(macOS)
            Button("Sign in") {
                deviceManager.dismissAccountSignInNotice()
                accountSignIn = AccountSignInAttempt(kept: {})
            }
            #endif
            Button(String(localized: "Got it")) {
                deviceManager.dismissAccountSignInNotice()
            }
        }
        // the sign-up's password ended with its code, entered on another
        // network: said once, on the main screens the sign-in opens
        .alert(
            String(localized: "The password from the sign-up no longer works, because the code was entered on another network. Set a new one for your next sign-in."),
            isPresented: Binding(
                get: { deviceManager.signUpPasswordRetired && viewModel.contentViewPath == .main },
                set: { presented in
                    if !presented {
                        deviceManager.setSignUpPasswordRetired(false)
                    }
                }
            )
        ) {
            Button(String(localized: "Got it")) {
                deviceManager.setSignUpPasswordRetired(false)
            }
        }
        #if os(macOS)
        .sheetOffTheFold(item: Binding(
            // a sign-out ends it: the sign-in is then the window's own
            get: { viewModel.contentViewPath == .main ? accountSignIn : nil },
            set: { accountSignIn = $0 }
        )) { attempt in
            if let api = deviceManager.api {
                AccountSignInSheet(api: api, kept: attempt.kept, dismiss: { accountSignIn = nil })
                    .environmentObject(ThemeManager.sheet)
                    .environmentObject(deviceManager)
                    .environmentObject(deepLinkRouter)
                    .environmentObject(snackbarManager)
                    .environmentObject(connectWalletProviderViewModel)
            }
        }
        #endif
        // the client limit refused the sign-in: what to do, and the device
        // list. No Get Pro here: the purchase needs a signed-in device, and
        // the server signs the apps in and holds a free plan at connect,
        // where the connect notice offers it.
        .alert(
            ClientLimitNotice.title,
            isPresented: Binding(
                get: { signInDeviceLimit != nil },
                set: { presented in
                    if !presented {
                        signInDeviceLimit = nil
                    }
                }
            ),
            presenting: signInDeviceLimit
        ) { limit in
            Button("Manage devices") {
                signInDeviceLimit = nil
                signInRetryMessage = nil
                signInManageDevices = limit
            }
            .accessibilityIdentifier("acceptance.clientLimit.signIn.manageDevices")
            Button("Cancel", role: .cancel) {
                signInDeviceLimit = nil
            }
        } message: { limit in
            Text(verbatim: ClientLimitNotice.body(offersUpgrade: limit.offersUpgrade))
        }
        .sheetOffTheFold(item: $signInManageDevices) { limit in
            ManageDevicesSheet(
                store: ManageDevicesStore.forSignIn(
                    api: limit.api,
                    networkJwt: limit.login.jwt,
                    retry: {
                        retrySignIn(limit)
                    }
                ),
                message: signInRetryMessage ?? ClientLimitNotice.body(offersUpgrade: limit.offersUpgrade),
                dismiss: {
                    signInManageDevices = nil
                }
            )
            .environmentObject(ThemeManager.sheet)
        }
        .environmentObject(deviceManager)
        .background(themeManager.currentTheme.backgroundColor)
        .environmentObject(snackbarManager)
        .environmentObject(connectWalletProviderViewModel)
        .onReceive(deviceManager.$device) { device in
  
            updatePath()

            // the product-event sender lives with the device session: bound to
            // its network space when the session comes up, closed when it ends.
            // The re-engagement rules bind beside it, on the same space and
            // queue, and let it go with the session
            if device != nil, let networkSpace = deviceManager.networkSpace {
                ClientEvents.shared.start(networkSpace: networkSpace)
                Reengagement.shared.start(networkSpace: networkSpace, eventQueue: ClientEvents.shared.eventQueue)
            } else if device == nil {
                ClientEvents.shared.stop(timeoutMillis: 500)
                Reengagement.shared.stop()
            }
            
        }
        .onReceive(deviceManager.$storedAuthenticationStartupState) { _ in
            updatePath()
        }
        .onReceive(connectViewModel.$connectionStatus) { status in
            // once per network: the first successful connection
            if status == .connected, let networkId = deviceManager.parsedJwt?.networkId?.idStr {
                ClientEvents.shared.connectFirst(networkId: networkId)
            }
        }
        
    }

    private var acceptanceBuildID: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "URAcceptanceBuildID") as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    
    private func updatePath() {
        updatePathWorkItem?.cancel()

        withAnimation {
            opacity = 0.0
        }

        let workItem = DispatchWorkItem {
            viewModel.updatePath(
                deviceManager.device,
                startupState: deviceManager.storedAuthenticationStartupState
            )
            withAnimation {
                opacity = 1.0
            }
        }
        updatePathWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }
    
    /// The person's ways out of the sign-in.
    private enum WayOut {
        /// Account's Sign out, and this app's own row under Sessions
        case signOut
        /// to another of the person's networks
        case switching
        /// to sign in anew: this device stays in its network with all it has,
        /// and the next sign-in finds it
        case signInAgain
    }

    /// Where this device is in the person's network, it asks first what goes
    /// with it and takes it out of it (SidecarSignOut), a switch only where
    /// something would be lost or left. `isKeyWarned` for a page that said
    /// itself that the payout key isn't saved. `started` runs once the
    /// sign-out has begun, which the person can refuse until then, and
    /// `finished` once a sign-in can start again; `stays` runs in their place
    /// when the person does refuse.
    private func signOut(
        _ way: WayOut, isKeyWarned: Bool = false, stays: (() -> Void)? = nil,
        started: (() -> Void)? = nil, finished: (() -> Void)? = nil
    ) {
        if way != .switching {
            // an invitation is kept for the switch into its Team alone
            TeamInvitationHeld.shared.forget()
        }
        let leave = {
            switch way {
            case .signOut:
                sidecarHost.signOut.begin { signOutOfApp(started: started, finished: finished) }
            case .switching:
                sidecarHost.signOut.begin(
                    onlyIfLost: true, signedOut: { signOutOfApp(started: started, finished: finished) }, stays: stays
                )
            case .signInAgain:
                signOutOfApp(started: started, finished: finished)
            }
        }
        let networkId = deviceManager.parsedJwt?.networkId?.idStr
        // asked first while it would lose what a guest paid for
        GuestPaidSignOut.shared.request(networkId: networkId, signOut: {
            if isKeyWarned {
                leave()
            } else {
                // warned first while the payout key isn't saved
                BittensorKeySignOut.shared.request(networkId: networkId, signOut: leave, stays: stays)
            }
        }, stays: stays)
    }

    private func signOutOfApp(started: (() -> Void)?, finished: (() -> Void)?) {
        Task {
            // no connect from here; the disconnect reaches the sdk before
            // the sign out, of this account only
            await connectViewModel.signOut(
                currentDevice: { deviceManager.device },
                logout: {
                    // the session's pending product events go out before it ends
                    ClientEvents.shared.stop()
                    // and the re-engagement object goes with its queue; the
                    // logout clears its state (Reengagement.signedOut)
                    Reengagement.shared.stop()
                    if deviceManager.logout(finished: finished) {
                        started?()
                    }
                }
            )
        }
    }

    /// Leaves this network for another of the person's (Team, DESIGN-UI A3 and
    /// TM2), as a sign-out and a sign-in with what the server gave for it. One
    /// that fails says so on the sign-in screen and isn't tried again.
    private func switchNetwork(to byJwt: TeamSecret, stays: @escaping () -> Void) {
        signOut(.switching, stays: stays, started: { isSwitchingNetwork = true }, finished: {
            Task {
                await signInAfterSwitch(byJwt)
                isSwitchingNetwork = false
            }
        })
    }

    private func signInAfterSwitch(_ byJwt: TeamSecret) async {
        let origin = deviceManager.networkLoginOrigin
        guard let request = deviceManager.beginNetworkLoginRequest(origin: origin) else {
            snackbarManager.showSnackbar(message: (deviceManager.networkLoginRefusal(origin: origin) ?? .unavailable).message)
            return
        }
        await handleSuccessWithJwt(.existing(byJwt.text), request: request)
    }

    private func handleSuccessWithJwt(_ login: NetworkLogin, request: NetworkLoginRequest) async {
        let result = await deviceManager.authenticateNetworkClient(login, request: request, accepted: {
            self.welcomeAnimationComplete = false
            self.introductionComplete = !login.newNetwork
        })
        guard request.isCurrent else { return }
        if case .success = result {
            // signed in: URnetwork was reached
            CantReachUrnetworkPrompt.shared.dismiss()
        }
        if case .failure(let error) = result, !(error is CancellationError) {
            if let clientLimit = error as? NetworkClientLimitError {
                // the network's client limit refused the sign-in: say what to
                // do, not that creating the network failed, and offer the
                // device list
                signInDeviceLimit = SignInDeviceLimit(
                    login: login,
                    api: request.api,
                    offersUpgrade: clientLimit.offersUpgrade
                )
            } else {
                // the account's cap of active sessions says how to free one
                snackbarManager.showSnackbar(message: SessionLimitReachedError.message(for: error)
                    ?? (isSwitchingNetwork
                        ? String(localized: "There was an error logging in")
                        : String(localized: "There was an error creating your network. Please try again later.")))
            }
        }
    }

    /**
     * A removal in the device list freed a slot: the refused sign-in again,
     * with the same login, as a new request (a request registers once) of the
     * login view now shown. The refused attempt was accepted before the
     * server refused it, which retired its login view's origin, so the
     * retry starts from the current one. Success leaves the list for the
     * app; another refusal keeps it open, saying why.
     */
    private func retrySignIn(_ limit: SignInDeviceLimit) {
        let origin = deviceManager.networkLoginOrigin
        guard let request = deviceManager.beginNetworkLoginRequest(origin: origin) else {
            // the list says why the sign-in can't start, rather than nothing
            signInRetryMessage = (deviceManager.networkLoginRefusal(origin: origin) ?? .unavailable).message
            return
        }
        Task {
            let result = await deviceManager.authenticateNetworkClient(limit.login, request: request, accepted: {
                self.welcomeAnimationComplete = false
                self.introductionComplete = !limit.login.newNetwork
            })
            guard request.isCurrent else { return }
            switch result {
            case .success:
                signInManageDevices = nil
                signInRetryMessage = nil
                CantReachUrnetworkPrompt.shared.dismiss()
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                if let clientLimit = error as? NetworkClientLimitError {
                    signInRetryMessage = ClientLimitNotice.body(offersUpgrade: clientLimit.offersUpgrade)
                } else {
                    signInRetryMessage = SessionLimitReachedError.message(for: error)
                        ?? String(localized: "There was an error creating your network. Please try again later.")
                }
            }
        }
    }
    
}

/// A sign-in the network's client limit refused, with what runs it again: its
/// login (the network's sign-in token), and the api it signs in on.
private struct SignInDeviceLimit: Identifiable {
    let id = UUID()
    let login: NetworkLogin
    let api: SdkApi
    let offersUpgrade: Bool
}
//
//#Preview {
//    ContentView(
//        api: SdkBringYourApi()
//    )
//        .environmentObject(ThemeManager.shared)
//}
