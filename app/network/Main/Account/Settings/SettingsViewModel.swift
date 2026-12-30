//
//  SettingsViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import Combine
import Foundation
import URnetworkSdk
import UserNotifications
#if os(macOS)
import ServiceManagement
#endif

/// The message shown when deleting the account fails: the generic error, then
/// the server's reason on the next line when it refused the deletion with one.
func deleteAccountFailureMessage(_ error: Error) -> String {
    let generic = String(localized: "Sorry, there was an error deleting your account.")
    if case NetworkDeleteError.refused(let message) = error {
        let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty {
            return "\(generic)\n\(reason)"
        }
    }
    return generic
}

/// One subscription Delete account's warning names, the sdk's
/// AccountDeletionSubscription (owner 2026-12-08: "Restore re-links + warn on
/// delete").
struct DeleteAccountSubscription: Equatable {
    /// SdkSubscriptionStoreApple, SdkSubscriptionStoreGoogle or SdkSubscriptionStoreStripe
    var store: String
    /// when its current period ends and the store bills again, unix
    /// milliseconds; 0 when the store did not say
    var periodEndTime: Int64
    /// deleting the account cancels it (Google Play, Stripe); never the App Store's
    var deletionCancels: Bool

    /// Its line: when it renews, in its store's words.
    var line: String {
        let date = periodEndTime > 0
            ? Date(timeIntervalSince1970: TimeInterval(periodEndTime) / 1000).formatted(date: .abbreviated, time: .omitted)
            : "—"
        switch store {
        case SdkSubscriptionStoreApple:
            return String(localized: "Your App Store subscription renews on \(date).")
        case SdkSubscriptionStoreGoogle:
            return String(localized: "Your Google Play subscription renews on \(date).")
        default:
            return String(localized: "Your UR Pro subscription renews on \(date).")
        }
    }

    /// What deleting the account does to it, the sdk's deletion_cancels.
    var effect: String {
        deletionCancels
            ? String(localized: "Deleting your account cancels this subscription, and any time left on it is lost.")
            : String(localized: "Deleting your account doesn't cancel this subscription. Cancel it first, or it keeps charging you.")
    }
}

/// The page that cancels a store's subscription, the sdk's
/// AccountDeletionViewController.CancelPage: the page to open, or the line
/// that says why there is none. The Stripe billing portal needs the network
/// credential; when the server rejected it, or the api no longer holds it, the
/// controller answers sign_in_again, which no retry fixes, so the line says to
/// sign in again, as the apps say for not_sent (owner 2026-12-17).
enum SubscriptionCancelPage: Equatable {
    case opened(URL)
    case failed(String)

    /// The controller's answer: its url, or "" with an
    /// SdkAccountDeletionCancelPageError* id.
    static func of(url: String, errorId: String) -> SubscriptionCancelPage {
        if errorId == SdkAccountDeletionCancelPageErrorNone, !url.isEmpty, let page = URL(string: url) {
            return .opened(page)
        }
        if errorId == SdkAccountDeletionCancelPageErrorSignInAgain {
            return .failed(String(localized: "Sign in again, then try once more."))
        }
        return unavailable
    }

    /// No page could be made: tapping again may work.
    static var unavailable: SubscriptionCancelPage {
        .failed(String(localized: "Couldn't open the subscription portal. Please try again."))
    }
}

/// A Team that the deletion would leave with too few admins, as the sdk names
/// it (account_deletion_teams.go).
struct DeleteAccountTeam: Equatable, Identifiable {
    let networkId: String
    /// written by a person
    let name: String
    let reasonId: String

    var id: String { networkId }

    var line: String {
        let team = sidecarName(name)
        switch reasonId {
        case SdkSidecarTeamErrorAdminsUnsigned:
            return sidecarText("delete_account_team_unsigned", team)
        case SdkSidecarTeamErrorTooFewAdmins:
            return sidecarText("delete_account_team_too_few", team)
        default:
            // also a reason that a later sdk names
            return sidecarText("delete_account_team_unread", team)
        }
    }

    /// Where the person does it: among the Team's people, or, signed in to
    /// another network, where they go to the Team's.
    func route(currentNetworkId: String?) -> TeamRoute {
        networkId == currentNetworkId ? .people : .networks
    }
}

/// Delete account's warning about store subscriptions, the sdk's
/// AccountDeletionSnapshot. A subscription keeps billing after its account is
/// deleted, so the deletion's confirmation names each one that will bill the
/// network again. The sdk's AccountDeletionViewController decides all of it:
/// whether it is still checking (the confirmation waits), whether the check
/// failed (the general caution), and which subscriptions, with when each
/// renews and whether deleting the account stops it. Its cancel pages are the
/// controller's too (SettingsView.ViewModel.cancelPage).
struct DeleteAccountWarning: Equatable {
    /// no check has ended yet
    var checking = true
    /// the check failed: the general caution
    var checkFailed = false
    /// the confirmation names `subscriptions`
    var showWarning = false
    /// the App Store's first, then Google Play's, then Stripe's
    var subscriptions: [DeleteAccountSubscription] = []
    /// where the network's mail, saved logins, sessions and files are, an
    /// SdkAccountDeletionStorage… value; "" for a network that has none of it
    var storage = ""
    /// the deletion takes another network than the one signed in to, such as from a
    /// Team: a copy made here has nothing of it
    var isOtherNetwork = false
    /// the Teams that couldn't change their admins any more without the person
    var teams: [DeleteAccountTeam] = []
    /// whether there are such Teams couldn't be read
    var teamsUnread = false

    /// A snapshot of the controller's; none reads as checking.
    static func of(_ snapshot: SdkAccountDeletionSnapshot?) -> DeleteAccountWarning {
        guard let snapshot else {
            return DeleteAccountWarning()
        }
        var subscriptions: [DeleteAccountSubscription] = []
        if let list = snapshot.subscriptions {
            for i in 0..<list.len() {
                guard let subscription = list.get(i) else {
                    continue
                }
                subscriptions.append(DeleteAccountSubscription(
                    store: subscription.store,
                    periodEndTime: subscription.periodEndTime,
                    deletionCancels: subscription.deletionCancels
                ))
            }
        }
        return DeleteAccountWarning(
            checking: snapshot.checking,
            checkFailed: snapshot.checkFailed,
            showWarning: snapshot.showWarning,
            subscriptions: subscriptions,
            storage: snapshot.storage,
            isOtherNetwork: snapshot.otherNetwork,
            teams: sidecarValues(snapshot.teams?.len(), { snapshot.teams?.get($0) }) {
                DeleteAccountTeam(networkId: $0.networkId, name: $0.name, reasonId: $0.reasonId)
            },
            teamsUnread: snapshot.teamsUnread
        )
    }

    /// What the person can do first for each Team that still needs them (owner
    /// decision 1446). The deletion doesn't wait for it. None while it is read.
    var teamLines: [String] {
        guard !checking else { return [] }
        return teams.map(\.line) + (teamsUnread ? [sidecarText("delete_account_teams_unread")] : [])
    }

    /// The Teams that the confirmation opens.
    var shownTeams: [DeleteAccountTeam] {
        checking ? [] : teams
    }

    /// What the deletion takes for good, and that the person takes out first
    /// what they want to keep (owner decisions 1167, 1172 and 1497). None while it is
    /// read, and for a network without Burner and Bot.
    var storageLines: [String] {
        guard !checking, storage != SdkAccountDeletionStorageNone else { return [] }
        let lost: String
        switch storage {
        case SdkAccountDeletionStorageHosted:
            lost = sidecarText("delete_account_storage_hosted")
        case SdkAccountDeletionStorageOwnDevices:
            lost = sidecarText("delete_account_storage_own_devices")
        default:
            // also a place that a later sdk names
            lost = sidecarText("delete_account_storage_either")
        }
        let lines = [sidecarText("delete_account_effect"), lost, sidecarText("delete_account_take_out_first")]
        return isOtherNetwork ? lines + [sidecarText("takeout_before_delete_personal")] : lines
    }

    /// The confirmation leads to a copy only where that has what the deletion takes.
    var offersTakeout: Bool { !storageLines.isEmpty && !isOtherNetwork }

    /// The subscriptions the confirmation names, each with its Cancel subscription.
    var shownSubscriptions: [DeleteAccountSubscription] {
        showWarning ? subscriptions : []
    }

    /// The confirmation's lines: the general caution when the check failed,
    /// else for each subscription when it renews and what deleting the
    /// account does to it.
    var lines: [String] {
        if checkFailed {
            return [String(localized: "Couldn't check your subscriptions. Deleting your account doesn't cancel an App Store subscription, so if you have one, cancel it first.")]
        }
        return shownSubscriptions.map { subscription in
            "\(subscription.line) \(subscription.effect)"
        }
    }
}

/// Hears each change of Delete account's warning, on an sdk thread.
private class AccountDeletionChangeListener: NSObject, SdkAccountDeletionListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func accountDeletionChanged(_ snapshot: SdkAccountDeletionSnapshot?) {
        callback()
    }
}

/// Gets a subscription's cancel page, once, on an sdk thread: its url, or ""
/// with an SdkAccountDeletionCancelPageError* id.
private class AccountDeletionCancelPageAnswer: NSObject, SdkAccountDeletionCancelPageCallbackProtocol {
    private let answer: (String, String) -> Void
    init(answer: @escaping (String, String) -> Void) {
        self.answer = answer
    }
    func result(_ url: String?, errorId: String?) {
        answer(url ?? "", errorId ?? "")
    }
}

extension SettingsView {
    
    @MainActor
    class ViewModel: ObservableObject {
        
        let api: UrApiServiceProtocol
        
        @Published var version: String = ""
        
        /**
         * Release notes: the version row opens the bundled note, in the app's
         * language, under this build's version as the row shows it, beside
         * the note's date. Nil when the app has no note, and the row opens
         * nothing.
         */
        let releaseNotes: ReleaseNotesPresentation?
        @Published var isPresentedReleaseNotes: Bool = false

        var networkUserViewModel: NetworkUserViewModel?
        
        init(api: UrApiServiceProtocol, networkUserViewModel: NetworkUserViewModel? = nil) {
            self.api = api
            self.networkUserViewModel = networkUserViewModel
            self.seedphraseChange = networkUserViewModel?.seedphraseChange ?? SeedphraseChange()
            
            let version = Sdk.version()
            // the version exactly as the row shows it (SettingsForm), beside
            // the note's date (owner 2026-11-19)
            self.releaseNotes = ReleaseNotes.bundled?.presentation(
                version: version.isEmpty ? "0.0.0" : version,
                localization: ReleaseNotes.appLocalization
            )

            checkNotificationSettings()
            
            self.version = version

            // told before the change, so it is read on the next turn
            seedphraseChanges = seedphraseChange.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    MainActor.assumeIsolated {
                        self?.showSeedphraseChange()
                    }
                }
        }

        /// Opens the release notes; nil when there are none to open.
        var presentReleaseNotes: (() -> Void)? {
            guard releaseNotes != nil else {
                return nil
            }
            return { [weak self] in
                self?.isPresentedReleaseNotes = true
            }
        }
        
        private var isCheckingNotificationSettings = true

        @Published var canReceiveNotifications: Bool = false {
            didSet {
                guard !isCheckingNotificationSettings, canReceiveNotifications == true else { return }
                requestNotificationAuthorization()
            }
        }
        
        /**
         * Delete account
         */
        @Published var isPresentedDeleteAccountConfirmation: Bool = false
        @Published var isDeletingNetwork: Bool = false
        
        /**
         * Delete account's warning about store subscriptions (owner
         * 2026-12-08: "Restore re-links + warn on delete"). Each Delete
         * account opens the sdk's AccountDeletionViewController, which checks
         * the network's App Store, Google Play and Stripe subscriptions; the
         * confirmation opens once the check ended, with a line for each one
         * that will bill the network again, or the general caution when the
         * check failed. Meanwhile Delete account waits. The controller stays
         * open after it, for the confirmation's Cancel subscription, until
         * the next Delete account.
         */
        @Published private(set) var deleteAccountWarning = DeleteAccountWarning()
        /// a check runs before the confirmation opens: Delete account waits
        @Published private(set) var isCheckingDeleteAccountSubscriptions = false
        private var accountDeletionController: SdkAccountDeletionViewController?
        private var accountDeletionSub: SdkSubProtocol?
        /// the Delete accounts waiting for the check to end: true once it
        /// ended, false when a later one replaced it
        private var accountDeletionWaiting: [CheckedContinuation<Bool, Never>] = []
        
        /**
         * Device
         */
        @Published private(set) var deviceId: SdkId? = nil
        @Published private(set) var deviceName: String = ""
        @Published private(set) var deviceSpec: String = ""
        @Published var isPresentedRenameDevice: Bool = false
        @Published var editingDeviceName: String = ""
        @Published private(set) var isUpdatingDeviceName: Bool = false

        let domain = "SettingsViewModel"

        func fetchDeviceInfo(_ clientId: SdkId?) async {

            guard let clientId = clientId else {
                return
            }

            do {
                let result = try await api.getNetworkClients()

                guard let clients = result.clients else {
                    return
                }

                for i in 0..<clients.len() {
                    guard let info = clients.get(i) else {
                        continue
                    }
                    if info.clientId?.idStr == clientId.idStr {
                        self.deviceId = info.deviceId
                        self.deviceName = !info.deviceName.isEmpty ? info.deviceName : info.deviceDescription
                        self.deviceSpec = info.deviceSpec
                        break
                    }
                }
            } catch(let error) {
                print("[\(domain)] Error fetching device info: \(error)")
            }

        }

        func presentRenameDevice() {
            editingDeviceName = deviceName
            isPresentedRenameDevice = true
        }

        func updateDeviceName() async -> Result<Void, Error> {

            guard let deviceId = deviceId else {
                return .failure(DeviceInfoError.resultEmpty)
            }

            let name = editingDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                return .failure(DeviceInfoError.resultEmpty)
            }

            isUpdatingDeviceName = true

            do {
                try await api.deviceSetName(deviceId: deviceId, deviceName: name)
                self.deviceName = name
                isUpdatingDeviceName = false
                return .success(())
            } catch(let error) {
                isUpdatingDeviceName = false
                return .failure(error)
            }

        }
        
        private func checkNotificationSettings() {
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                switch settings.authorizationStatus {
                case .notDetermined:
                    Task { @MainActor in
                        self.isCheckingNotificationSettings = false
                    }
                case .denied:
                    Task { @MainActor in
                        self.isCheckingNotificationSettings = false
                    }
                case .authorized, .provisional, .ephemeral:
                    Task { @MainActor in
                        self.canReceiveNotifications = true
                        self.isCheckingNotificationSettings = false
                    }
                    
                @unknown default:
                    print("Unknown notification settings.")
                    Task { @MainActor in
                        self.isCheckingNotificationSettings = false
                    }
                }
            }
        }
        
        private func requestNotificationAuthorization() {
            
            print("requestNotificationAuthorization hit")
            
            let center = UNUserNotificationCenter.current()
            center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                if let error = error {
                    // Handle the error here.
                    print("Error requesting authorization: \(error.localizedDescription)")
                }
                
                if !granted {
                    print("Notification authorization denied.")
                    DispatchQueue.main.async {
                        self.canReceiveNotifications = false
                    }
                }
            }
            
            
        }
        
        /// Checks the network's subscriptions before the deletion's
        /// confirmation: opens the sdk's controller and returns once its check
        /// ended (answered or failed), true; false when a later Delete account
        /// replaced it. Without an api nothing can be checked, and the
        /// confirmation shows the general caution.
        func checkSubscriptionsBeforeDeletion() async -> Bool {
            closeAccountDeletion()
            guard let controller = api.openAccountDeletionViewController() else {
                deleteAccountWarning = DeleteAccountWarning(checking: false, checkFailed: true)
                return true
            }
            accountDeletionController = controller
            // each change, heard on an sdk thread, is drawn on the main thread
            // from the snapshot as it is by then
            accountDeletionSub = controller.add(AccountDeletionChangeListener { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.accountDeletionChanged()
                    }
                }
            })
            controller.start()
            accountDeletionChanged()
            guard deleteAccountWarning.checking else {
                return true
            }
            isCheckingDeleteAccountSubscriptions = true
            return await withCheckedContinuation { continuation in
                accountDeletionWaiting.append(continuation)
            }
        }
        
        /// The page that cancels the store's subscription, the controller's
        /// CancelPage: the store's page, or a Stripe billing portal made now,
        /// which expires minutes later, so the caller opens it at once; or
        /// the line that says why none could be made (SubscriptionCancelPage).
        func cancelPage(_ store: String) async -> SubscriptionCancelPage {
            guard let controller = accountDeletionController else {
                return .unavailable
            }
            return await withCheckedContinuation { continuation in
                controller.cancelPage(store, callback: AccountDeletionCancelPageAnswer { url, errorId in
                    continuation.resume(returning: SubscriptionCancelPage.of(url: url, errorId: errorId))
                })
            }
        }
        
        private func accountDeletionChanged() {
            guard let controller = accountDeletionController else {
                return
            }
            deleteAccountWarning = DeleteAccountWarning.of(controller.getSnapshot())
            if !deleteAccountWarning.checking {
                endAccountDeletionWait(checked: true)
            }
        }
        
        private func endAccountDeletionWait(checked: Bool) {
            isCheckingDeleteAccountSubscriptions = false
            let waiting = accountDeletionWaiting
            accountDeletionWaiting = []
            waiting.forEach { $0.resume(returning: checked) }
        }
        
        private func closeAccountDeletion() {
            accountDeletionSub?.close()
            accountDeletionSub = nil
            accountDeletionController?.close()
            accountDeletionController = nil
            deleteAccountWarning = DeleteAccountWarning()
            endAccountDeletionWait(checked: false)
        }
        
        deinit {
            accountDeletionSub?.close()
            accountDeletionController?.close()
        }
        
        /// The id of the network that is gone, as the server named it, "" where it
        /// didn't.
        func deleteAccount() async -> Result<String, Error> {
            
            if isDeletingNetwork {
                return .failure(NetworkDeleteError.inProgress)
            }
            
            self.isDeletingNetwork = true
                
            do {
                   
                let result = try await api.deleteAccount()
                
                self.isDeletingNetwork = false
                
                // the server refuses a deletion it cannot complete (e.g. a
                // subscription it could not cancel) with an error in the
                // result; the account still exists
                if let error = result.error {
                    return .failure(NetworkDeleteError.refused(message: error.message))
                }
                
                return .success(result.deletedNetworkId)
                
            }
            catch(let error) {
                self.isDeletingNetwork = false
                return .failure(error)
            }
            
        }
        
        
        // MARK: - Seedphrase Management
        
        @Published var presentSeedphraseSheet: Bool = false
        @Published var generatedSeedphrase: String = ""
        @Published var isGeneratingSeedphrase: Bool = false
        @Published var isRegeneratingSeedphrase: Bool = false
        @Published var presentSeedphraseConfirmation: Bool = false
        @Published var seedphraseError: String?
        
        @Published private(set) var pendingSeedphraseAction: SeedphraseChange.Kind = .generate

        /// what is being made and what came of it, on any Settings page
        private let seedphraseChange: SeedphraseChange
        private var seedphraseChanges: AnyCancellable?
        private var isOnScreen = false

        /// Settings appeared or went, also under another page.
        func setOnScreen(_ onScreen: Bool) {
            isOnScreen = onScreen
            showSeedphraseChange()
        }

        /// Only the page that shows takes the answer, whichever one asked.
        private func showSeedphraseChange() {
            isGeneratingSeedphrase = seedphraseChange.running == .generate
            isRegeneratingSeedphrase = seedphraseChange.running == .regenerate
            guard isOnScreen else { return }
            if let phrase = seedphraseChange.phrase, !presentSeedphraseSheet {
                generatedSeedphrase = phrase
                presentSeedphraseSheet = true
            }
            if let line = seedphraseChange.takeLine() {
                seedphraseError = line
            }
        }

        /// A failure that no page says now waits for the next one: the phrase
        /// that the person has may no longer work.
        private func endSeedphraseChange() {
            let line = isOnScreen ? nil : seedphraseError
            if !isOnScreen {
                seedphraseError = nil
            }
            seedphraseChange.failed(line)
        }
        
        func confirmGenerateSeedphrase() {
            pendingSeedphraseAction = .generate
            presentSeedphraseConfirmation = true
        }
        
        func confirmRegenerateSeedphrase() {
            pendingSeedphraseAction = .regenerate
            presentSeedphraseConfirmation = true
        }
        
        func executePendingSeedphraseAction() async {
            switch pendingSeedphraseAction {
            case .generate:
                await executeGenerateSeedphrase()
            case .regenerate:
                await executeRegenerateSeedphrase()
            }
        }
        
        func executeGenerateSeedphrase() async {
            guard seedphraseChange.begin(.generate) else { return }
            seedphraseError = nil
            
            do {
                let result = try await api.generateSeedphrase()
                self.presentSeedphraseConfirmation = false
                seedphraseChange.made(result.seedphrase)
                // Refresh user data to get updated auth_types
                refreshNetworkUser()
            } catch(let error) {
                self.presentSeedphraseConfirmation = false
                // never the call's own text (owner decision 5)
                self.seedphraseError = Self.generateSeedphraseFailureText(error)
                recheckNetworkUserIfUnsure(error)
                endSeedphraseChange()
            }
        }
        
        func executeRegenerateSeedphrase() async {
            guard seedphraseChange.begin(.regenerate) else { return }
            seedphraseError = nil
            
            do {
                let result = try await api.regenerateSeedphrase()
                self.presentSeedphraseConfirmation = false
                seedphraseChange.made(result.seedphrase)
                // Refresh user data to get updated auth_types
                refreshNetworkUser()
            } catch(let error) {
                self.presentSeedphraseConfirmation = false
                // never the call's own text (owner decision 5)
                self.seedphraseError = Self.regenerateSeedphraseFailureText(error)
                recheckNetworkUserIfUnsure(error)
                endSeedphraseChange()
            }
        }

        /// A seedphrase generate that failed: the server's words for a
        /// refusal it worded, couldn't confirm for an unknown outcome (the
        /// screen then offers Regenerate if one was made), busy, sign in
        /// again, else it couldn't make one.
        nonisolated static func generateSeedphraseFailureText(_ error: Error) -> String {
            apiFailureText(
                error,
                failed: String(localized: "Couldn't make a recovery phrase. Try again."),
                outcomeUnknown: String(localized: "We couldn't confirm whether a recovery phrase was made. Wait a moment, then check this screen before trying again: if it offers Regenerate, one was made.")
            )
        }

        /// The same for a regenerate, whose unknown outcome may have replaced
        /// the phrase: a new one now is the safe way on.
        nonisolated static func regenerateSeedphraseFailureText(_ error: Error) -> String {
            apiFailureText(
                error,
                failed: String(localized: "Couldn't make a new recovery phrase. Try again."),
                outcomeUnknown: String(localized: "We couldn't confirm whether a new recovery phrase was made. Your previous phrase may no longer work. Make a new one now.")
            )
        }

        /// A change whose outcome is unknown may have happened: the network
        /// user's sign-in methods are read again, so the screen the line
        /// points to is current.
        private func recheckNetworkUserIfUnsure(_ error: Error) {
            guard ApiFailure.of(error)?.outcomeUnknown == true else {
                return
            }
            refreshNetworkUser()
        }

        /// Also after this page closed: the next one shows the same user.
        private func refreshNetworkUser() {
            Task { [networkUserViewModel] in
                _ = await networkUserViewModel?.refreshNetworkUser()
            }
        }
        
        func dismissSeedphraseSheet() {
            self.presentSeedphraseSheet = false
            self.generatedSeedphrase = ""
            seedphraseChange.saved()
        }
        
        // MARK: - Auth Method Management
        
        @Published var presentAddAuthSheet: Bool = false
        /// Change email (EmailChangeSheet), offered while the account has an
        /// email sign-in
        @Published var presentEmailChangeSheet: Bool = false
        @Published var presentRemoveAuthConfirmation: Bool = false
        @Published var authTypeToRemove: String?
        @Published var isAddingAuth: Bool = false
        @Published var isRemovingAuth: Bool = false
        @Published var addAuthError: String?
        @Published var removeAuthError: String?
        
        func presentRemoveAuth(_ authType: String) {
            self.authTypeToRemove = authType
            self.presentRemoveAuthConfirmation = true
        }
        
        func executeRemoveAuth() async {
            guard let authType = authTypeToRemove else { return }
            isRemovingAuth = true
            removeAuthError = nil
            
            do {
                let _ = try await api.removeAuth(authType: authType)
                self.isRemovingAuth = false
                self.presentRemoveAuthConfirmation = false
                self.authTypeToRemove = nil
                // Refresh user data to get updated auth_types
                Task { [weak self] in
                    _ = await self?.networkUserViewModel?.refreshNetworkUser()
                }
            } catch(let error) {
                self.isRemovingAuth = false
                // never the call's own text (owner decision 5)
                self.removeAuthError = Self.removeAuthFailureText(error)
                recheckNetworkUserIfUnsure(error)
            }
        }

        /// A sign-in method's remove that failed: the server's words for a
        /// refusal it worded, couldn't confirm for an unknown outcome, busy,
        /// sign in again, else it couldn't remove it.
        nonisolated static func removeAuthFailureText(_ error: Error) -> String {
            apiFailureText(
                error,
                failed: String(localized: "We couldn't remove the sign-in method. Try again."),
                outcomeUnknown: String(localized: "We couldn't confirm the change to your sign-in methods. Check the list before trying again.")
            )
        }
        
    }
    
}
