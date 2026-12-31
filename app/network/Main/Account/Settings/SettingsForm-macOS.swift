//
//  SettingsForm-macOS.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 7/18/25.
//

import SwiftUI
import URnetworkSdk

#if os(macOS)
struct SettingsForm_macOS: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    // what the row that leads to hosted proxies says and opens
    @EnvironmentObject var proFeaturesNoticeStore: ProFeaturesNoticeStore
    #if DIRECT_DOWNLOAD
    // the direct-download build updates itself from the official releases
    // (DirectUpdater); the App Store build updates through the store
    @EnvironmentObject var directUpdater: DirectUpdater
    #endif

    let urApiService: UrApiServiceProtocol
    let clientId: SdkId?;
    let version: String
    // opens the release notes from the version card; nil when the app has
    // none, and the card is not tappable
    let presentReleaseNotes: (() -> Void)?
    // the "Send me product updates" and "Send me earnings emails" rows'
    // (ProductUpdatesRow, EarningsEmailRow)
    let accountPreferencesViewModel: AccountPreferencesViewModel
    let copyToPasteboard: (_ value: String) -> Void
    let presentDeleteAccountConfirmation: () -> Void
    // the sdk checks the network's subscriptions before the deletion's
    // confirmation (SettingsView.ViewModel): Delete account waits
    let isCheckingDeleteAccountSubscriptions: Bool
    let navigate: (AccountNavigationPath) -> Void
    // Get Pro on the hosted proxies row: the connect screen's upgrade sheet
    let openUpgradeSheet: () -> Void
    let provideEnabled: Bool
    let providePaused: Bool
    let deviceName: String
    let deviceSpec: String
    let presentRenameDevice: () -> Void

    @Binding var canReceiveNotifications: Bool
    @Binding var launchAtStartupEnabled: Bool
    
    let networkUserViewModel: NetworkUserViewModel?
    let viewModel: SettingsView.ViewModel
    
    // a tick turned on in this visit counts as turned on from the
    // product-updates prompt once the prompt's Open Settings lands here
    @State private var productUpdatesSurface = SdkProductUpdatesSurfaceSettings

    var provideIndicatorColor: Color {
        if !provideEnabled {
            return .urCoral
        } else if providePaused {
            return .urYellow
        } else {
            return .urGreen
        }
    }
    
    var body: some View {
        ScrollViewReader { proxy in
            form
                .productUpdatesPromptLanding(proxy: proxy, surface: $productUpdatesSurface)
        }
        // a load of the network user that failed (at start, or since) is
        // tried again each time Settings shows
        .onAppear {
            networkUserViewModel?.loadIfNeeded()
        }
    }

    private var form: some View {
        
        GeometryReader { geometry in
                    
            ScrollView(.vertical) {

                VStack {

                    HStack {
                        UrLabel(text: "Client ID")

                        Spacer()
                    }
                    
                    /**
                     * Copy client id
                     */
                    Button(action: {
                        if let clientId = clientId?.idStr {

                            copyToPasteboard(clientId)

                            snackbarManager.showSnackbar(message: String(localized: "Client ID copied to clipboard"))
                        }
                    }) {
                        HStack {
                            Text(clientId?.idStr ?? "")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                            Spacer()
                            Image(systemName: "document.on.document")
                        }
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)
                    
                    // MARK: - Seedphrase Management
                    
                    HStack {
                        UrLabel(text: "Seedphrase")
                        
                        Spacer()
                    }
                    
                    VStack(alignment: .leading) {
                        if let networkUser = networkUserViewModel?.networkUser {
                            let hasSeedphrase = authTypesContains(networkUser.authTypes, "seedphrase")
                            if hasSeedphrase {
                            HStack {
                                Button(action: {
                                    viewModel.confirmRegenerateSeedphrase()
                                }) {
                                    Text("Regenerate Seedphrase")
                                }
                                if viewModel.isRegeneratingSeedphrase {
                                    ProgressView().scaleEffect(0.7)
                                }
                                Spacer()
                            }
                            .disabled(viewModel.isRegeneratingSeedphrase)
                        } else {
                            HStack {
                                Button(action: {
                                    viewModel.confirmGenerateSeedphrase()
                                }) {
                                    Text("Generate Seedphrase")
                                }
                                if viewModel.isGeneratingSeedphrase {
                                    ProgressView().scaleEffect(0.7)
                                }
                                Spacer()
                            }
                            .disabled(viewModel.isGeneratingSeedphrase)
                        }
                    } else if let loadFailure = networkUserViewModel?.loadFailure,
                              networkUserViewModel?.isFetchingNetworkUser != true {
                        // the load failed; Sign-In Methods offers Try again
                        Text(verbatim: NetworkUserViewModel.loadFailureText(loadFailure))
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Loading...")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    
                    Text("A seedphrase lets you recover your account if you lose access.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)
                    
                    // MARK: - Sign-In Methods
                    
                    HStack {
                        UrLabel(text: "Sign-In Methods")
                        
                        Spacer()
                    }
                    
                    VStack(alignment: .leading) {
                        if let networkUser = networkUserViewModel?.networkUser {
                            let authMethods = parseAuthMethods(networkUser)

                            ForEach(authMethods, id: \.self) { method in
                                HStack {
                                    Text(methodDisplayName(method))
                                        .font(themeManager.currentTheme.bodyFont)
                                    Spacer()
                                    Button(role: .destructive) {
                                        viewModel.presentRemoveAuth(method)
                                    } label: {
                                        Text("Remove")
                                    }
                                }
                                Spacer().frame(height: 8)
                            }

                            Spacer().frame(height: 4)

                            // the account's email sign-in changes with a code
                            // to each address (EmailChangeSheet)
                            if !networkUser.emailSignIn().isEmpty {
                                Button(action: {
                                    viewModel.presentEmailChangeSheet = true
                                }) {
                                    Text("Change email")
                                }

                                Spacer().frame(height: 8)
                            }

                            Button(action: {
                                viewModel.presentAddAuthSheet = true
                            }) {
                                Text("Add sign-in method")
                            }
                        } else if let networkUserViewModel,
                                  let loadFailure = networkUserViewModel.loadFailure,
                                  !networkUserViewModel.isFetchingNetworkUser {
                            // the load failed: say so in its kind's words,
                            // never a spinner that never ends (support 10280)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: NetworkUserViewModel.loadFailureText(loadFailure))
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button(action: {
                                    networkUserViewModel.loadIfNeeded()
                                }) {
                                    Text("Try again")
                                }
                            }
                        } else {
                            HStack {
                                Text("Loading sign-in methods...")
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                Spacer()
                                ProgressView().scaleEffect(0.7)
                            }
                        }
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)
                    
                    /**
                     * System
                     */
                    HStack {
                        UrLabel(text: "System")
                        
                        Spacer()
                    }
                    
                    VStack(alignment: .leading) {

                        HStack {

                            Toggle(isOn: $launchAtStartupEnabled) {
                                Text("Launch URnetwork on system startup")
                                    .font(themeManager.currentTheme.bodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                            }

                            Spacer()
                        }

                        Divider()

                        /**
                         * Appearance: Dark, Light or Auto
                         */
                        AppearanceSettingRow()
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)
                    
                    
                    HStack {
                        UrLabel(text: "Account")
                        
                        Spacer()
                    }
                    
                    VStack {
                        
                        HStack {
                            Text("Auth code")
                                .font(themeManager.currentTheme.bodyFont)
                            
                            Spacer()
                            
                            AuthCodeCreate(
                                api: urApiService,
                                copyToPasteboard: copyToPasteboard
                            )
                            
                        }
                        
                        HStack {
                            Text("Created auth codes expire after 5 minutes")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                            
                            Spacer()
                        }
                        
                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        HStack {
                            Text("Balance Codes")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.transferBalanceCodes)
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        /**
                         * Restore purchases (finding A3): the only
                         * user-triggerable App Store resync — recovers a paid
                         * subscription the app never observed (lost webhook,
                         * purchase on another device, reinstall).
                         */
                        HStack {
                            Text("Restore purchases")
                                .font(themeManager.currentTheme.bodyFont)
                            Spacer()
                            if subscriptionManager.isRestoringPurchases {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !subscriptionManager.isRestoringPurchases else {
                                return
                            }
                            Task {
                                let outcome = await subscriptionManager.restorePurchases()
                                if outcome == .restored {
                                    subscriptionBalanceViewModel.startPolling()
                                }
                                if let message = subscriptionManager.restoreResultMessage {
                                    snackbarManager.showSnackbar(message: message)
                                }
                            }
                        }


                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)

                    /**
                     * Device
                     */
                    HStack {
                        UrLabel(text: "Device")

                        Spacer()
                    }

                    VStack {

                        HStack {
                            Text("Name")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            Spacer()
                            Text(deviceName.isEmpty ? "—" : deviceName)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                                .lineLimit(1)
                            Image(systemName: "pencil")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            presentRenameDevice()
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        HStack {
                            Text("Spec")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            Spacer()
                            Text(deviceSpec.isEmpty ? "—" : deviceSpec)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        /**
                         * Manage devices: the network's devices and hosted
                         * proxies, each removable to free a slot of the plan
                         */
                        HStack {
                            Text("Manage devices")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.manageDevices)
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("acceptance.settings.manageDevices")

                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 32)

                    /**
                     * Connections
                     */
                    HStack {
                        UrLabel(text: "Connections")

                        Spacer()
                    }
                    
                    VStack {
                        
                        HStack {
                            Picker(
                                selection: $deviceManager.provideControlMode
                            ) {
                                ForEach(ProvideControlMode.allCases) { mode in
                                    Text(provideControlModeLabel(mode))
                                        .font(themeManager.currentTheme.bodyFont)
                                        
                                }
                            } label: {
                                
                                HStack {
                                    Circle()
                                        .frame(width: 8, height: 8)
                                        .foregroundColor(provideIndicatorColor)
                                    
                                    
                                    Text("Provide mode")
                                        .font(themeManager.currentTheme.bodyFont)
                                }
                                
                            }
                            .accentColor(themeManager.currentTheme.textColor)
                            
                            // beside the picker, outside the label the picker
                            // lays out itself
                            HelpButton(topic: .providing)
                            
                            Spacer()
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        // what providing does while this Mac runs on battery
                        HStack {
                            ProvidePowerModePicker()

                            Spacer()
                        }

                        // the provider extender row (EXTENDER.md N7), only while
                        // the device reports the role supported, so an
                        // unsupported device shows this card as before
                        if deviceManager.extenderProvideStatus.supported {
                            Spacer().frame(height: 16)
                            Divider()
                            Spacer().frame(height: 16)
                            ExtenderProvideRow(kind: .setting)
                            // the lag.dev speed tests switch rides on the role
                            Spacer().frame(height: 12)
                            ExtenderMeasurementsRow()
                            // and so does the router port mapping, off by
                            // default (EXTENDER.md S10)
                            Spacer().frame(height: 12)
                            ExtenderPortMappingRow()
                        }
                        
                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        HStack {
                         
                            Toggle(isOn: Binding(
                                get: { !deviceManager.routeLocal },
                                set: { deviceManager.routeLocal = !$0 }
                            )) {
                                KillSwitchLabel()
                            }
                            
                            Spacer()
                            
                        }
                        
                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        HStack {
                            Text("Blocked locations")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.blockedLocations)
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        /**
                         * Excluded exit locations: places, such as a US
                         * state, the connection's picks avoid
                         * (ExcludedExitLocationsView)
                         */
                        HStack {
                            Text("Excluded exit locations")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.excludedExitLocations)
                        }
                        .accessibilityAddTraits(.isButton)

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        /**
                         * VLESS: a VLESS server the client strategy also
                         * dials through, stored in the network space
                         */
                        HStack {
                            Text("VLESS")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.vless)
                        }
                        
                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        /**
                         * Hotspot proxy: the devices on this Mac's hotspot or
                         * Internet Sharing use URnetwork through a proxy in
                         * the tunnel extension (HotspotProxyView)
                         */
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Hotspot proxy")
                                Text("Share URnetwork with the devices on your hotspot.")
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.hotspotProxy)
                        }
                        .accessibilityAddTraits(.isButton)

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        // cloud proxies: the app has no protocol switch, so
                        // WireGuard, OpenVPN, SOCKS and HTTPS profiles for a TV,
                        // a console or a router are created on ur.io (SPEC D7)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Use on a TV, console or router")
                                Text(proFeaturesNoticeStore.hostedProxiesEntry.note)
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                            }
                            Spacer()
                            Image(systemName: proFeaturesNoticeStore.hostedProxiesEntry.symbolName)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if proFeaturesNoticeStore.hostedProxiesEntry.opensUpgrade {
                                openUpgradeSheet()
                                return
                            }
                            #if canImport(AppKit)
                            NSWorkspace.shared.open(CloudProxyLink.url)
                            #endif
                        }
                        
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    
                    Spacer().frame(height: 32)
                    
                    /**
                     * Sharing limits: what this device shares with others,
                     * after the provide settings above
                     */
                    HStack {
                        UrLabel(text: "Sharing limits")

                        Spacer()
                    }

                    ProvideShareLimitsRows()
                        .padding()
                        .background(themeManager.currentTheme.tintedBackgroundBase)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 32)

                    /**
                     * Notifications
                     */
                    
                    HStack {
                        UrLabel(text: "Notifications")
                        
                        Spacer()
                    }
                    
                    VStack(alignment: .leading) {

                        HStack {
                            // TODO: this should be a different UI element
                            // once notifications are enabled, they cannot revoke them through our UI
                            Toggle(isOn: $canReceiveNotifications) {
                                Text("Receive connection notifications")
                                    .font(themeManager.currentTheme.bodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)

                            }
                            .disabled(canReceiveNotifications)

                            Spacer()
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        // the reminders after 14 and 30 days without a connection
                        HStack {
                            ConnectionRemindersToggle()

                            Spacer()
                        }
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 16)

                    // the free trial's reminder, on by default
                    HStack {
                        TrialReminderToggle()

                        Spacer()
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 16)

                    // the data and plan alerts' notifications, on by default
                    // (DataPlanAlertsToggle)
                    HStack {
                        DataPlanAlertsToggle()

                        Spacer()
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    
                    Spacer().frame(height: 32)
                    
                    HStack {
                        UrLabel(text: "Stay in touch")
                        
                        Spacer()
                    }
                    
                    VStack(alignment: .leading) {
                     
                        // product updates; with no email login, the email
                        // field they go to as well (ProductUpdatesRow)
                        ProductUpdatesRow(model: accountPreferencesViewModel, surface: productUpdatesSurface)
                            .id(ProductUpdatesRow.scrollId)
                        
                        // the earnings email after each epoch, only for a
                        // network that signs in with an email; the divider
                        // above it comes with it (EarningsEmailRow)
                        EarningsEmailRow(model: accountPreferencesViewModel)

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        HStack {
                            Text("Join the community on [Discord](https://discord.com/invite/RUNZXMwPRK)")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            
                            Spacer()
                            
                            Button(action: {
                                #if canImport(AppKit)
                                NSWorkspace.shared.open(SupportContact.discordUrl)
                                #endif
                            }) {
                                Image(systemName: "arrow.forward")
                                    .foregroundColor(themeManager.currentTheme.textColor)
                            }
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        // support email: Discord is unreachable in some regions
                        HStack {
                            Text("Contact support at [support@ur.io](mailto:support@ur.io)")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)

                            Spacer()

                            Button(action: {
                                #if canImport(AppKit)
                                NSWorkspace.shared.open(SupportContact.emailUrl)
                                #endif
                            }) {
                                Image(systemName: "arrow.forward")
                                    .foregroundColor(themeManager.currentTheme.textColor)
                            }
                        }
                        
                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)
                        
                        /**
                         * DePIN Hub Link
                         */
                        DePinHubSettingsLinkRow()
                        
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    
                    Spacer().frame(height: 32)
                    
                    /**
                     * Developer
                     */
                    HStack {
                        UrLabel(text: "Developer")

                        Spacer()
                    }

                    VStack(alignment: .leading) {

                        // the logs "send feedback with logs" uploads, to the
                        // share sheet, and their last lines (LogExport.swift)
                        ExportLogsRow()

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        HStack {
                            Text("View Logs")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.logViewer)
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        HStack {
                            Text("Open developer tools")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            navigate(.developer)
                        }
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 32)

                    #if DIRECT_DOWNLOAD
                    /**
                     * Software update (direct-download build only)
                     */
                    HStack {
                        UrLabel(text: "Software update")

                        Spacer()
                    }

                    VStack(alignment: .leading) {

                        HStack {
                            Toggle(isOn: $directUpdater.automaticChecksEnabled) {
                                Text("Check for updates automatically")
                                    .font(themeManager.currentTheme.bodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                            }

                            Spacer()
                        }

                        Spacer().frame(height: 16)
                        Divider()
                        Spacer().frame(height: 16)

                        HStack(alignment: .top) {
                            Text(DirectUpdaterCopy.status(for: directUpdater.phase))
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("acceptance.account.settings.update.status")

                            Spacer()

                            if directUpdater.phase.isBusy {
                                ProgressView().scaleEffect(0.7)
                            } else if let action = DirectUpdaterCopy.action(for: directUpdater.phase) {
                                Button(action: {
                                    switch action {
                                    case .check:
                                        directUpdater.checkNow()
                                    case .install:
                                        directUpdater.install()
                                    case .reveal:
                                        directUpdater.revealDownload()
                                    }
                                }) {
                                    Text(action.title)
                                }
                                .accessibilityIdentifier("acceptance.account.settings.update.action")
                            }
                        }

                        if let lastCheck = directUpdater.lastCheck {
                            Spacer().frame(height: 8)
                            Text("Last checked \(lastCheck, format: .relative(presentation: .named))")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }

                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 32)
                    #endif

                    HStack {
                        UrLabel(text: "Version and Build info")

                        Spacer()
                    }
                    
                    /**
                     * Version, which opens the release notes, and Copy beside it
                     */
                    HStack(spacing: 0) {
                        if let presentReleaseNotes {
                            Button(action: presentReleaseNotes) {
                                versionRow
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            // the card's label is the one above it
                            .accessibilityLabel(Text("Version and Build info"))
                            .accessibilityValue(Text(verbatim: shownVersion))
                            .accessibilityHint("Release notes")
                        } else {
                            versionRow
                        }

                        CopyVersionButton(
                            version: shownVersion,
                            copyToPasteboard: copyToPasteboard
                        )
                        .padding(.trailing)
                    }
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 16)

                    HStack {
                        Link(destination: URL(string: "https://ur.xyz")!) {
                            Text("Uses the UR Protocol")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }

                        Spacer()
                    }

                    Spacer().frame(height: 16)

                    HStack {
                        Text("Licenses")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        navigate(.licenses)
                    }
                    .padding()
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Spacer().frame(height: 64)

                    Button(role: .destructive, action: {
                        presentDeleteAccountConfirmation()
                    }) {
                        Text("Delete account")
                    }
                    .disabled(isCheckingDeleteAccountSubscriptions)
                    .accessibilityIdentifier("acceptance.account.delete.request")
                    if isCheckingDeleteAccountSubscriptions {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Checking your subscriptions…")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                    }
                    
                    Spacer().frame(height: 12)
                    
                }
                .padding()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: geometry.size.height)
                
            }
            .accessibilityIdentifier("acceptance.account.settings.scroll")
        }
    }
    
    private var shownVersion: String {
        version.isEmpty ? "0.0.0" : version
    }

    /// The version and build, with the chevron of the cards that open
    /// something when it opens the release notes.
    private var versionRow: some View {
        HStack {
            Text(shownVersion)
                .font(themeManager.currentTheme.bodyFont)

            Spacer()

            if presentReleaseNotes != nil {
                Image(systemName: "chevron.right")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityHidden(true)
            }
        }
        .padding()
    }

}
#endif

//#Preview {
//    SettingsForm_macOS()
//}
