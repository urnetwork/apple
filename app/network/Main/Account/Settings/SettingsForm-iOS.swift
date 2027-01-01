//
//  SettingsForm-iOS.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 7/18/25.
//

import SwiftUI
import URnetworkSdk

#if os(iOS)
struct SettingsForm_iOS: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var sidecarShell: SidecarShell
    // what the row that leads to hosted proxies says and opens
    @EnvironmentObject var proFeaturesNoticeStore: ProFeaturesNoticeStore

    let urApiService: UrApiServiceProtocol
    let clientId: SdkId?;
    let version: String
    // opens the release notes from the version row; nil when the app has
    // none, and the row is not tappable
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
    
    let networkUserViewModel: NetworkUserViewModel?
    let viewModel: SettingsView.ViewModel
    
    // a tick turned on in this visit counts as turned on from the
    // product-updates prompt once the prompt's Open Settings lands here
    @State private var productUpdatesSurface = SdkProductUpdatesSurfaceSettings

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

        Form {

            Section("Client ID") {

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
                }
                .buttonStyle(.plain)
                
            }
            
            // MARK: - Seedphrase Management

            Section("Seedphrase") {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if let networkUser = networkUserViewModel?.networkUser {
                        let hasSeedphrase = authTypesContains(networkUser.authTypes, "seedphrase")
                        if hasSeedphrase {
                            Button(action: {
                                viewModel.confirmRegenerateSeedphrase()
                            }) {
                                HStack {
                                    Text("Regenerate Seedphrase")
                                        .font(themeManager.currentTheme.bodyFont)
                                    Spacer()
                                    if viewModel.isRegeneratingSeedphrase {
                                        KitSpinner()
                                    }
                                }
                            }
                            .disabled(viewModel.isRegeneratingSeedphrase)
                        } else {
                            Button(action: {
                                viewModel.confirmGenerateSeedphrase()
                            }) {
                                HStack {
                                    Text("Generate Seedphrase")
                                        .font(themeManager.currentTheme.bodyFont)
                                    Spacer()
                                    if viewModel.isGeneratingSeedphrase {
                                        KitSpinner()
                                    }
                                }
                            }
                            .disabled(viewModel.isGeneratingSeedphrase)
                        }
                    } else {
                        Button(action: {
                            viewModel.confirmGenerateSeedphrase()
                        }) {
                            HStack {
                                Text("Generate Seedphrase")
                                    .font(themeManager.currentTheme.bodyFont)
                                Spacer()
                                if viewModel.isGeneratingSeedphrase {
                                    KitSpinner()
                                }
                            }
                        }
                        .disabled(viewModel.isGeneratingSeedphrase)
                    }
                    
                    Text("A seedphrase lets you recover your account if you lose access.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }

            // MARK: - Sign-In Methods

            Section("Sign-In Methods") {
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
                    }

                    // the account's email sign-in changes with a code to
                    // each address (EmailChangeSheet)
                    if !networkUser.emailSignIn().isEmpty {
                        Button(action: {
                            viewModel.presentEmailChangeSheet = true
                        }) {
                            Text("Change email")
                        }
                    }

                    Button(action: {
                        viewModel.presentAddAuthSheet = true
                    }) {
                        Text("Add sign-in method")
                    }
                } else if let networkUserViewModel,
                          let loadFailure = networkUserViewModel.loadFailure,
                          !networkUserViewModel.isFetchingNetworkUser {
                    // the load failed: say so in its kind's words, never a
                    // spinner that never ends (support 10280)
                    VStack(alignment: .leading, spacing: KitSpace.s) {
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
                        KitSpinner()
                    }
                }
            }
            
            Section("Account") {
                /**
                 * Update referral code
                 */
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
                }
                
                HStack {
                    Text("Balance Codes")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.transferBalanceCodes)
                }

                /**
                 * Restore purchases (finding A3): the only user-triggerable
                 * App Store resync — recovers a paid subscription the app
                 * never observed (lost webhook, purchase on another device,
                 * reinstall), and an App Review expectation.
                 */
                HStack {
                    Text("Restore purchases")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    if subscriptionManager.isRestoringPurchases {
                        KitSpinner()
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
            
            Section("Device") {

                /**
                 * Device name, editable
                 */
                Button(action: {
                    presentRenameDevice()
                }) {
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
                }
                .buttonStyle(.plain)

                /**
                 * Device spec, read only
                 */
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

                /**
                 * Manage devices: the network's devices and hosted proxies,
                 * each removable to free a slot of the plan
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

            Section("Connections") {

                /**
                 * Connections
                 */
                
                HStack {
                    ProvideControlPicker()
                }
                
                UrSwitchToggle(isOn: $deviceManager.allowProvidingCell) {
                    Text("Allow providing on cellular network")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }

                // what providing does while this device runs on battery
                ProvidePowerModePicker()
                
                
                UrSwitchToggle(isOn: Binding(
                    get: { !deviceManager.routeLocal },
                    set: { deviceManager.routeLocal = !$0 }
                ), takesLabel: false) {
                    KillSwitchLabel()
                }
                
                HStack {
                    Text("Blocked locations")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        // .renderingMode(.)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.blockedLocations)
                    // navigate to blocked
                }

                /**
                 * Excluded exit locations: places, such as a US state, the
                 * connection's picks avoid (ExcludedExitLocationsView)
                 */
                HStack {
                    Text("Excluded exit locations")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.excludedExitLocations)
                }
                .accessibilityAddTraits(.isButton)

                /**
                 * VLESS: a VLESS server the client strategy also dials
                 * through, stored in the network space
                 */
                HStack {
                    Text("VLESS")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.vless)
                }

                /**
                 * Hotspot proxy: the devices on this device's Personal
                 * Hotspot use URnetwork through a proxy in the tunnel
                 * extension (HotspotProxyView)
                 */
                HStack {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        Text("Hotspot proxy")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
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
                
                /**
                 * Cloud proxies: the app has no protocol switch, so WireGuard,
                 * OpenVPN, SOCKS and HTTPS profiles for a TV, a console or a
                 * router are created on ur.io (SPEC D7)
                 */
                HStack {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        Text("Use on a TV, console or router")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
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
                    #if canImport(UIKit)
                    UIApplication.shared.open(CloudProxyLink.url, options: [:], completionHandler: nil)
                    #endif
                }
                
            }
            
            /**
             * Sharing limits: what this device shares with others, after the
             * provide settings above
             */
            Section("Sharing limits") {
                ProvideShareLimitsRows()
            }

            Section("Stay in touch") {
                /**
                 * Notifications
                 */
                
                
                // TODO: this should be a different UI element
                // once notifications are enabled, they cannot revoke them through our UI
                UrSwitchToggle(isOn: $canReceiveNotifications) {
                    Text("Receive connection notifications")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    
                }
                if canReceiveNotifications, sidecarShell.screen.isOpen {
                    // approvals and mail reach a closed app by a push, or by
                    // the app's own look, and iOS may let neither run
                    Text(sidecarText("sidecar_notice_late"))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                
                /**
                 * Product updates; with no email login, the email field
                 * they go to as well (ProductUpdatesRow)
                 */
                ProductUpdatesRow(model: accountPreferencesViewModel, surface: productUpdatesSurface)
                    .id(ProductUpdatesRow.scrollId)

                /**
                 * The earnings email after each epoch, only for a network
                 * that signs in with an email (EarningsEmailRow)
                 */
                EarningsEmailRow(model: accountPreferencesViewModel)

                /**
                 * The slow internet notification, only here
                 */
                SlowInternetNotifyToggle()

                // the free trial's reminder, on by default
                TrialReminderToggle()

                /**
                 * The data and plan alerts' notifications, on by default
                 * (DataPlanAlertsToggle)
                 */
                DataPlanAlertsToggle()

                /**
                 * The reminders after 14 and 30 days without a connection
                 */
                ConnectionRemindersToggle()

                /**
                 * Discord Link
                 */
                HStack {
                    Text("Join the community on [Discord](https://discord.com/invite/RUNZXMwPRK)")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    
                    Spacer()
                    
                    Button(action: {
                        #if canImport(UIKit)
                        UIApplication.shared.open(SupportContact.discordUrl, options: [:], completionHandler: nil)
                        #endif
                    }) {
                        Image(systemName: "arrow.up.right.square")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }

                /**
                 * Support email: Discord is unreachable in some regions
                 */
                HStack {
                    Text("Contact support at [support@ur.io](mailto:support@ur.io)")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)

                    Spacer()

                    Button(action: {
                        #if canImport(UIKit)
                        UIApplication.shared.open(SupportContact.emailUrl, options: [:], completionHandler: nil)
                        #endif
                    }) {
                        Image(systemName: "envelope")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }
                
                /**
                 * DePIN Hub Link
                 */
                
                DePinHubSettingsLinkRow()
                
            }
            
            Section("General") {
                /**
                 * Appearance: Dark, Light or Auto
                 */
                AppearanceSettingRow()
                    .padding(.vertical, KitSpace.xs)

                /**
                 * Version, which opens the release notes, and Copy beside it
                 */
                HStack(spacing: KitSpace.l) {
                    if let presentReleaseNotes {
                        Button(action: presentReleaseNotes) {
                            versionRow
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Release notes")
                    } else {
                        versionRow
                    }

                    CopyVersionButton(
                        version: shownVersion,
                        copyToPasteboard: copyToPasteboard
                    )
                }

                Link(destination: URL(string: "https://ur.xyz")!) {
                    Text("Uses the UR Protocol")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }

                HStack {
                    Text("Licenses")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.licenses)
                }
            }

            // the sidecar's, while its shell is open
            SidecarSettingsRows(navigate: navigate)

            Section("Developer") {
                // the logs "send feedback with logs" uploads, to the share
                // sheet, and their last lines (LogExport.swift)
                ExportLogsRow()

                HStack {
                    Text("View Logs")
                        .font(themeManager.currentTheme.bodyFont)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    navigate(.logViewer)
                }

                // a row of Account while the sidecar's tabs show
                if !sidecarShell.screen.isOpen {
                    HStack {
                        Text("Open developer tools")
                            .font(themeManager.currentTheme.bodyFont)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        navigate(.developer)
                    }
                }
            }


            Section("Danger") {
                Button(role: .destructive, action: {
                    presentDeleteAccountConfirmation()
                }) {
                    Text("Delete account")
                }
                .disabled(isCheckingDeleteAccountSubscriptions)
                .accessibilityIdentifier("acceptance.account.delete.request")
                if isCheckingDeleteAccountSubscriptions {
                    HStack(spacing: KitSpace.s) {
                        KitSpinner()
                        Text("Checking your subscriptions…")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }
            }
            
            
        }
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
    }
    
    private var shownVersion: String {
        version.isEmpty ? "0.0.0" : version
    }

    /// The version and build, with the chevron of the rows that open
    /// something when it opens the release notes.
    private var versionRow: some View {
        HStack {

            Text("Version and Build info")
                .font(themeManager.currentTheme.bodyFont)

            Spacer()

            Text(shownVersion)
                .font(themeManager.currentTheme.bodyFont)

            if presentReleaseNotes != nil {
                Image(systemName: "chevron.right")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityHidden(true)
            }
        }
    }

}
#endif

//#Preview {
//    SettingsForm_iOS()
//}
