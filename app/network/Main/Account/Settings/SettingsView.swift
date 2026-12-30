//
//  SettingsView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import SwiftUI
import URnetworkSdk
#if os(macOS)
import ServiceManagement
#endif

struct SettingsView: View {
    
    @StateObject private var viewModel: ViewModel
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel
    // every build: Delete account's Back up first opens the Key screen through it
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var sidecarHost: SidecarHost
    // in front with its window shown: the product updates are read again on
    // a return, as the address's confirmation lands outside the app
    @Environment(\.presentationActive) private var presentationActive
    // whether the payout key on this device isn't saved: read off the main
    // actor before the deletion's confirmation opens (confirmDeleteAccount)
    @State private var deleteAccountKeyNeedsBackup = false
    // the sign-ins at other companies that go with the account
    @StateObject private var signInsLeft = DeleteAccountSignInsModel()
    @State private var isEndingSignIns = false
    // the confirmation's Cancel subscription opens the page the sdk gives
    @Environment(\.openURL) private var openURL

    var clientId: SdkId?
    @ObservedObject var accountPreferencesViewModel: AccountPreferencesViewModel
    
    let api: UrApiServiceProtocol
    let navigate: (AccountNavigationPath) -> Void
    // Get Pro on the hosted proxies row: the connect screen's upgrade sheet
    let openUpgradeSheet: () -> Void
    let networkUserViewModel: NetworkUserViewModel?
    
    init(
        api: UrApiServiceProtocol,
        clientId: SdkId?,
        accountPreferencesViewModel: AccountPreferencesViewModel,
        navigate: @escaping (AccountNavigationPath) -> Void,
        openUpgradeSheet: @escaping () -> Void,
        networkUserViewModel: NetworkUserViewModel? = nil
    ) {
        _viewModel = StateObject(wrappedValue: ViewModel(api: api, networkUserViewModel: networkUserViewModel))
        self.clientId = clientId
        self.accountPreferencesViewModel = accountPreferencesViewModel
        self.navigate = navigate
        self.openUpgradeSheet = openUpgradeSheet
        self.api = api
        self.networkUserViewModel = networkUserViewModel
    }
    
    var body: some View {
        
        #if os(iOS)
            SettingsForm_iOS(
                urApiService: api,
                clientId: clientId,
                version: viewModel.version,
                presentReleaseNotes: viewModel.presentReleaseNotes,
                accountPreferencesViewModel: accountPreferencesViewModel,
                copyToPasteboard: copyToPasteboard,
                presentDeleteAccountConfirmation: confirmDeleteAccount,
                isCheckingDeleteAccountSubscriptions: viewModel.isCheckingDeleteAccountSubscriptions
                    || signInsLeft.shown.isReading || isEndingSignIns,
                navigate: navigate,
                openUpgradeSheet: openUpgradeSheet,
                provideEnabled: deviceManager.provideEnabled,
                providePaused: deviceManager.providePaused,
                deviceName: viewModel.deviceName,
                deviceSpec: viewModel.deviceSpec,
                presentRenameDevice: viewModel.presentRenameDevice,
                canReceiveNotifications: $viewModel.canReceiveNotifications,
                networkUserViewModel: networkUserViewModel,
                viewModel: viewModel,
            )
            .readsSettingsToConfirm()
            .background(themeManager.currentTheme.backgroundColor)
            .task {
                await viewModel.fetchDeviceInfo(clientId)
            }
            .onAppear {
                accountPreferencesViewModel.settingsAppeared()
            }
            .onChange(of: presentationActive) { active in
                if active {
                    accountPreferencesViewModel.refresh()
                }
            }
            .releaseNotesSheet(isPresented: $viewModel.isPresentedReleaseNotes, presentation: viewModel.releaseNotes)
            .alert("Device name", isPresented: $viewModel.isPresentedRenameDevice) {
                TextField("Device name", text: $viewModel.editingDeviceName)
                Button("Save") {
                    Task {
                        await saveDeviceName()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: accountPreferencesViewModel.saveErrorMessage) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    accountPreferencesViewModel.clearSaveErrorMessage()
                }
            }
            // a seedphrase or a sign-in method's remove that failed says so
            // (it said nothing before), in the app's words by the sdk's kind
            .onChange(of: viewModel.seedphraseError) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    viewModel.seedphraseError = nil
                }
            }
            .onChange(of: viewModel.removeAuthError) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    viewModel.removeAuthError = nil
                }
            }
            .confirmationDialog(
                "Are you sure you want to delete your account?",
                isPresented: $viewModel.isPresentedDeleteAccountConfirmation,
                titleVisibility: .visible
            ) {
                // the phrase can't be recovered once the key goes with the account
                if deleteAccountKeyNeedsBackup {
                    Button("Back up first") {
                        deepLinkRouter.openEarningsKeyScreen()
                    }
                    .accessibilityIdentifier("acceptance.account.delete.backUpFirst")
                }
                // each subscription that will bill the network again: the
                // page that cancels it, the sdk's
                ForEach(viewModel.deleteAccountWarning.shownSubscriptions, id: \.store) { subscription in
                    Button("Cancel subscription") {
                        openCancelPage(subscription.store)
                    }
                }
                // each Team that still needs the person's signature
                ForEach(viewModel.deleteAccountWarning.shownTeams) { team in
                    Button {
                        openTeam(team)
                    } label: {
                        Text(verbatim: sidecarText("provider_key_open", sidecarName(team.name)))
                    }
                }
                // a copy to keep. Deleting doesn't wait for it
                if viewModel.deleteAccountWarning.offersTakeout {
                    Button {
                        navigate(.sidecar(.storage(.takeout)))
                    } label: {
                        Text(verbatim: sidecarText("takeout_before_delete"))
                    }
                }
                // where the person removes a sign-in's access themselves
                ForEach(signInsLeft.shown.pages) { signIn in
                    Button {
                        signIn.page.map { openURL($0) }
                    } label: {
                        Text(verbatim: sidecarText("delete_account_connections_page", sidecarName(signIn.name)))
                    }
                }
                Button("Delete account", role: .destructive) { deleteAccount() }
                    .disabled(!signInsLeft.shown.canDelete)
                    .accessibilityIdentifier("acceptance.account.delete.confirm")
                if signInsLeft.shown.canDeleteAnyway {
                    Button(role: .destructive) { deleteAccount(anyway: true) } label: {
                        Text(verbatim: sidecarText("delete_account_connections_anyway"))
                    }
                }
            } message: {
                if !deleteAccountMessage.isEmpty {
                    Text(deleteAccountMessage)
                }
            }
            .sheetOffTheFold(isPresented: $viewModel.presentSeedphraseSheet) {
                SeedphraseDisplayView(
                    seedphrase: viewModel.generatedSeedphrase,
                    onConfirmed: { _ in
                        viewModel.dismissSeedphraseSheet()
                    }
                )
                .environmentObject(ThemeManager.sheet)
            }
            .confirmationDialog(
                replacesSeedphrase ? "Regenerate Seedphrase" : "Generate a recovery seedphrase?",
                isPresented: $viewModel.presentSeedphraseConfirmation,
                titleVisibility: .visible
            ) {
                Button(replacesSeedphrase ? "Regenerate Seedphrase" : "Generate") {
                    Task {
                        await viewModel.executePendingSeedphraseAction()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                // the phrase that the person has saved ends with the new one
                if replacesSeedphrase {
                    Text("Your recovery phrase can't be shown again, so a new one will be made and shown once. Any recovery phrase you saved before will stop working.")
                } else {
                    Text("A seedphrase lets you recover your account if you lose access. Store it safely.")
                }
            }
            .onAppear { viewModel.setOnScreen(true) }
            .onDisappear { viewModel.setOnScreen(false) }
            .confirmationDialog(
                "Remove this sign-in method?",
                isPresented: $viewModel.presentRemoveAuthConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    Task {
                        await viewModel.executeRemoveAuth()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let authType = viewModel.authTypeToRemove {
                    Text("Are you sure you want to remove \(authType) as a sign-in method?")
                }
            }
            .sheetOffTheFold(isPresented: $viewModel.presentAddAuthSheet) {
                AddAuthSheet(api: api, networkUserViewModel: networkUserViewModel)
                    .environmentObject(ThemeManager.sheet)
                    .environmentObject(snackbarManager)
                    .environmentObject(connectWalletProviderViewModel)
                    // the api origin Microsoft's and X's browser sign-ins
                    // start on
                    .environmentObject(deviceManager)
            }
            .sheetOffTheFold(isPresented: $viewModel.presentEmailChangeSheet) {
                EmailChangeSheet(api: api, networkUserViewModel: networkUserViewModel)
                    .environmentObject(ThemeManager.sheet)
            }

        #elseif os(macOS)
            SettingsForm_macOS(
                urApiService: api,
                clientId: clientId,
                version: viewModel.version,
                presentReleaseNotes: viewModel.presentReleaseNotes,
                accountPreferencesViewModel: accountPreferencesViewModel,
                copyToPasteboard: copyToPasteboard,
                presentDeleteAccountConfirmation: confirmDeleteAccount,
                isCheckingDeleteAccountSubscriptions: viewModel.isCheckingDeleteAccountSubscriptions
                    || signInsLeft.shown.isReading || isEndingSignIns,
                navigate: navigate,
                openUpgradeSheet: openUpgradeSheet,
                provideEnabled: deviceManager.provideEnabled,
                providePaused: deviceManager.providePaused,
                deviceName: viewModel.deviceName,
                deviceSpec: viewModel.deviceSpec,
                presentRenameDevice: viewModel.presentRenameDevice,
                canReceiveNotifications: $viewModel.canReceiveNotifications,
                networkUserViewModel: networkUserViewModel,
                viewModel: viewModel
            )
            .readsSettingsToConfirm()
            .task {
                await viewModel.fetchDeviceInfo(clientId)
            }
            .onAppear {
                accountPreferencesViewModel.settingsAppeared()
            }
            .onChange(of: presentationActive) { active in
                if active {
                    accountPreferencesViewModel.refresh()
                }
            }
            .releaseNotesSheet(isPresented: $viewModel.isPresentedReleaseNotes, presentation: viewModel.releaseNotes)
            .alert("Device name", isPresented: $viewModel.isPresentedRenameDevice) {
                TextField("Device name", text: $viewModel.editingDeviceName)
                Button("Save") {
                    Task {
                        await saveDeviceName()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: accountPreferencesViewModel.saveErrorMessage) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    accountPreferencesViewModel.clearSaveErrorMessage()
                }
            }
            // a seedphrase or a sign-in method's remove that failed says so
            // (it said nothing before), in the app's words by the sdk's kind
            .onChange(of: viewModel.seedphraseError) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    viewModel.seedphraseError = nil
                }
            }
            .onChange(of: viewModel.removeAuthError) { newValue in
                if let newValue {
                    snackbarManager.showSnackbar(message: newValue)
                    viewModel.removeAuthError = nil
                }
            }
            .confirmationDialog(
                "Are you sure you want to delete your account?",
                isPresented: $viewModel.isPresentedDeleteAccountConfirmation,
                titleVisibility: .visible
            ) {
                // the phrase can't be recovered once the key goes with the account
                if deleteAccountKeyNeedsBackup {
                    Button("Back up first") {
                        deepLinkRouter.openEarningsKeyScreen()
                    }
                    .accessibilityIdentifier("acceptance.account.delete.backUpFirst")
                }
                // each subscription that will bill the network again: the
                // page that cancels it, the sdk's
                ForEach(viewModel.deleteAccountWarning.shownSubscriptions, id: \.store) { subscription in
                    Button("Cancel subscription") {
                        openCancelPage(subscription.store)
                    }
                }
                // each Team that still needs the person's signature
                ForEach(viewModel.deleteAccountWarning.shownTeams) { team in
                    Button {
                        openTeam(team)
                    } label: {
                        Text(verbatim: sidecarText("provider_key_open", sidecarName(team.name)))
                    }
                }
                // a copy to keep. Deleting doesn't wait for it
                if viewModel.deleteAccountWarning.offersTakeout {
                    Button {
                        navigate(.sidecar(.storage(.takeout)))
                    } label: {
                        Text(verbatim: sidecarText("takeout_before_delete"))
                    }
                }
                // where the person removes a sign-in's access themselves
                ForEach(signInsLeft.shown.pages) { signIn in
                    Button {
                        signIn.page.map { openURL($0) }
                    } label: {
                        Text(verbatim: sidecarText("delete_account_connections_page", sidecarName(signIn.name)))
                    }
                }
                Button("Delete account", role: .destructive) { deleteAccount() }
                    .disabled(!signInsLeft.shown.canDelete)
                    .accessibilityIdentifier("acceptance.account.delete.confirm")
                if signInsLeft.shown.canDeleteAnyway {
                    Button(role: .destructive) { deleteAccount(anyway: true) } label: {
                        Text(verbatim: sidecarText("delete_account_connections_anyway"))
                    }
                }
            } message: {
                if !deleteAccountMessage.isEmpty {
                    Text(deleteAccountMessage)
                }
            }
            .sheetOffTheFold(isPresented: $viewModel.presentSeedphraseSheet) {
                SeedphraseDisplayView(
                    seedphrase: viewModel.generatedSeedphrase,
                    onConfirmed: { _ in
                        viewModel.dismissSeedphraseSheet()
                    }
                )
                .environmentObject(ThemeManager.sheet)
                // the phrase is shown once
                .sheetHeld(true)
            }
            .confirmationDialog(
                replacesSeedphrase ? "Regenerate Seedphrase" : "Generate a recovery seedphrase?",
                isPresented: $viewModel.presentSeedphraseConfirmation,
                titleVisibility: .visible
            ) {
                Button(replacesSeedphrase ? "Regenerate Seedphrase" : "Generate") {
                    Task {
                        await viewModel.executePendingSeedphraseAction()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                // the phrase that the person has saved ends with the new one
                if replacesSeedphrase {
                    Text("Your recovery phrase can't be shown again, so a new one will be made and shown once. Any recovery phrase you saved before will stop working.")
                } else {
                    Text("A seedphrase lets you recover your account if you lose access. Store it safely.")
                }
            }
            .onAppear { viewModel.setOnScreen(true) }
            .onDisappear { viewModel.setOnScreen(false) }
            .confirmationDialog(
                "Remove this sign-in method?",
                isPresented: $viewModel.presentRemoveAuthConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    Task {
                        await viewModel.executeRemoveAuth()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let authType = viewModel.authTypeToRemove {
                    Text("Are you sure you want to remove \(authType) as a sign-in method?")
                }
            }
            .sheetOffTheFold(isPresented: $viewModel.presentAddAuthSheet) {
                AddAuthSheet(api: api, networkUserViewModel: networkUserViewModel)
                    .environmentObject(ThemeManager.sheet)
                    .environmentObject(snackbarManager)
                    .environmentObject(connectWalletProviderViewModel)
                    // the api origin the browser sign-ins start on
                    .environmentObject(deviceManager)
                    #if DIRECT_DOWNLOAD
                    // the Google, Apple, Microsoft and X browser returns
                    // (BrowserSso, ApiBrowserSignIn)
                    .environmentObject(deepLinkRouter)
                    #endif
            }
            .sheetOffTheFold(isPresented: $viewModel.presentEmailChangeSheet) {
                EmailChangeSheet(api: api, networkUserViewModel: networkUserViewModel)
                    .environmentObject(ThemeManager.sheet)
                    .frame(minWidth: KitSpace.dialogWide, minHeight: 420)
            }

        #endif
        
    }
    
    private func saveDeviceName() async {
        let result = await viewModel.updateDeviceName()
        switch result {
        case .success:
            snackbarManager.showSnackbar(message: String(localized: "Device name updated"))
        case .failure(let error):
            print("Error updating device name: \(error)")
            snackbarManager.showSnackbar(message: String(localized: "There was an error updating the device name."))
        }
    }

    /// Opens the deletion's confirmation once the store says whether the
    /// payout key on this device isn't saved, read on the store's queue, off
    /// the main actor (a keychain read waits on securityd), and the sdk's
    /// check of the network's subscriptions ended: their warning comes before
    /// the confirmation, and Delete account waits meanwhile.
    private func confirmDeleteAccount() {
        let networkId = deviceManager.parsedJwt?.networkId?.idStr
        readOnDeviceWorkQueue(BittensorLocalKeyStore.queue, {
            BittensorLocalKeyStore.shared.needsBackup(networkId: networkId)
        }) { keyNeedsBackup in
            deleteAccountKeyNeedsBackup = keyNeedsBackup
            Task {
                // false: a later Delete account replaced this check
                async let isLatest = viewModel.checkSubscriptionsBeforeDeletion()
                await signInsLeft.read(sidecarHost.openedSource)
                if await isLatest {
                    viewModel.isPresentedDeleteAccountConfirmation = true
                }
            }
        }
    }

    /// The confirmation's message: what is lost for good, the warning about
    /// store subscriptions (both the sdk's), then the Teams that still need the
    /// person, the sign-ins that go too, then the Bittensor key's, while it
    /// isn't backed up.
    private var deleteAccountMessage: String {
        var lines = viewModel.deleteAccountWarning.storageLines + viewModel.deleteAccountWarning.lines
        lines += viewModel.deleteAccountWarning.teamLines
        lines += signInsLeft.shown.lines
        if deleteAccountKeyNeedsBackup {
            lines.append(String(localized: "Your Bittensor key isn't backed up. Deleting your account also deletes it from this device, and URnetwork can't get it back."))
        }
        return lines.joined(separator: "\n\n")
    }

    private var replacesSeedphrase: Bool { viewModel.pendingSeedphraseAction == .regenerate }

    /// The person confirmed it: the sign-ins at other companies end first,
    /// since nothing can end them once the account is gone. Where one still
    /// stands the question is asked again, which names it.
    private func deleteAccount(anyway: Bool = false) {
        let signIn = deviceManager.deletingSignIn
        isEndingSignIns = true
        Task {
            let mayDelete = await signInsLeft.end(anyway: anyway)
            isEndingSignIns = false
            guard mayDelete else {
                viewModel.isPresentedDeleteAccountConfirmation = true
                return
            }
            // that took a while, and the yes was for this sign-in's account
            guard signIn.isStill(deviceManager.deletingSignIn) else { return }
            handleResult(await viewModel.deleteAccount(), signIn)
        }
    }

    private func openTeam(_ team: DeleteAccountTeam) {
        let route = team.route(currentNetworkId: deviceManager.parsedJwt?.networkId?.idStr)
        navigate(.sidecar(.team(route)))
    }

    /// Opens the page that cancels the store's subscription, the sdk's (the
    /// store's page, or a Stripe billing portal made now); one that could not
    /// be made says why (sign in again when the network credential stops the
    /// portal).
    private func openCancelPage(_ store: String) {
        Task {
            switch await viewModel.cancelPage(store) {
            case .opened(let url):
                openURL(url)
            case .failed(let line):
                snackbarManager.showSnackbar(message: line)
            }
        }
    }

    /// `signIn` is the one the person confirmed it in.
    private func handleResult(_ result: Result<String, Error>, _ signIn: DeletingSignIn) {
        switch result {
        case .success(let networkId):
            deviceManager.leaveDeletedNetwork(id: networkId, signIn, on: sidecarHost)
        case .failure(let error):
            // the account was not deleted: stay signed in so the user can retry
            print("Error deleting account: \(error)")
            snackbarManager.showSnackbar(message: deleteAccountFailureMessage(error))
        }
    }
    
    private func copyToPasteboard(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        #endif
    }
}
