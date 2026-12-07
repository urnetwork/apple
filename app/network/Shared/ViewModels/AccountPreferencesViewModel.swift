//
//  AccountPreferencesViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/14.
//
//  The account preferences behind Settings' "Send me product updates" row
//  (ProductUpdatesRow). What the row shows is the sdk's
//  (SdkNewProductUpdatesView): a network that signs in with an email keeps the
//  plain tick, which saves itself and snaps back when the save fails, as it
//  always did. A network with no email login (seed phrase, wallet, guest) gets
//  an email field under the tick. Turning that tick on sends the address with
//  its consent (SdkNewProductUpdatesSetArgs: the consent text version, this
//  app's platform, version and language as its event queue reports them, and
//  where the tick was turned on), and the server mails nothing until the
//  address confirms from the email it sends. A change answers with the
//  preferences after it, and the row is built again from them. Main actor
//  only.
//

import Foundation
import URnetworkSdk

private class GetAccountPreferencesCallback: SdkCallback<SdkAccountPreferencesGetResult, SdkAccountPreferencesGetCallbackProtocol>, SdkAccountPreferencesGetCallbackProtocol {
    func result(_ result: SdkAccountPreferencesGetResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class UpdateAccountPreferencesCallback: SdkCallback<SdkAccountPreferencesSetResult, SdkAccountPreferencesSetCallbackProtocol>, SdkAccountPreferencesSetCallbackProtocol {
    func result(_ result: SdkAccountPreferencesSetResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

@MainActor
class AccountPreferencesViewModel: ObservableObject {
    
    private var isLoadingPreferences = true
    private var isApplyingPreferenceState = false
    private var lastSavedCanReceiveProductUpdates = false
    // the reads and changes sent, counted: a read is shown only when nothing
    // was sent after it, so a read from before a change never undoes it
    private var preferencesRequestCount = 0
    // the field was typed in since the row was last built: a read that lands
    // meanwhile leaves the typing
    private var productUpdatesEmailEdited = false

    /// The row's tick. A change here is the plain tick's, which saves itself
    /// and snaps back when the save fails; the person's changes go through
    /// setProductUpdates, which checks the email row's address first.
    @Published var canReceiveProductUpdates: Bool = false {
        didSet {
            guard !isLoadingPreferences, !isApplyingPreferenceState else { return }
            guard oldValue != canReceiveProductUpdates else { return }
            self.updateAccountPreferences(canReceiveProductUpdates, previousValue: oldValue)
        }
    }

    /// What the row shows, as the sdk builds it from the last preferences
    /// read or answered: the plain tick, off, until the first.
    @Published private(set) var productUpdates: SdkProductUpdatesView? = SdkNewProductUpdatesView(nil)

    /// The email field: the address on file, or what is typed while the tick
    /// is off.
    @Published var productUpdatesEmail: String = "" {
        didSet {
            guard !isApplyingPreferenceState, oldValue != productUpdatesEmail else { return }
            productUpdatesEmailEdited = true
            // the line answered the address as it was
            if productUpdatesErrorMessage != nil {
                productUpdatesErrorMessage = nil
            }
        }
    }

    /// Why the email row's last change did not go through, in the app's
    /// words; nil for none.
    @Published private(set) var productUpdatesErrorMessage: String?
    
    @Published var isUpdatingAccountPreferences: Bool = false
    @Published private(set) var saveErrorMessage: String?

    func clearSaveErrorMessage() {
        // called from the settings view's observer of this value
        guard saveErrorMessage != nil else { return }
        saveErrorMessage = nil
    }

    let domain = "AccountPreferencesViewModel"
    
    var api: SdkApi?
    
    init(api: SdkApi?) {
        self.api = api
        self.fetchAccountPreferences()
    }
    
    /// Settings came on screen: the preferences are read again, and an older
    /// refusal's words go.
    func settingsAppeared() {
        productUpdatesErrorMessage = nil
        fetchAccountPreferences()
    }

    /// Reads the preferences again, as when the app comes back to the front
    /// while Settings shows: the address's confirmation lands outside the
    /// app.
    func refresh() {
        fetchAccountPreferences()
    }

    private func fetchAccountPreferences() {
        preferencesRequestCount += 1
        let requestCount = preferencesRequestCount
        
        Task {
        
            do {
                
                let result = try await Self.fetchPreferences(api: api)
                    
                // a later read or change shows the row as it is after this one
                if requestCount == preferencesRequestCount && !isUpdatingAccountPreferences {
                    self.applyPreferences(result)
                }
                self.isLoadingPreferences = false
                
            } catch(let error) {
                print("[\(domain)] Error fetching account preferences: \(error)")
                self.isLoadingPreferences = false
            }
            
        }
        
    }
    
    /// Shows preferences read or answered by a change: the row as the sdk
    /// builds it, and its tick. The field takes the address on file, except
    /// what was typed while the tick is off.
    private func applyPreferences(_ preferences: SdkAccountPreferencesGetResult) {
        let view = SdkNewProductUpdatesView(preferences)
        productUpdates = view
        let checked = view?.checked ?? false
        lastSavedCanReceiveProductUpdates = checked
        setCanReceiveProductUpdates(checked)
        if checked || !productUpdatesEmailEdited {
            isApplyingPreferenceState = true
            productUpdatesEmail = view?.email ?? ""
            isApplyingPreferenceState = false
            productUpdatesEmailEdited = false
        }
    }

    private func setCanReceiveProductUpdates(_ value: Bool) {
        isApplyingPreferenceState = true
        canReceiveProductUpdates = value
        isApplyingPreferenceState = false
    }

    /**
     * The person turned the row's tick. `surface` is where
     * (SdkProductUpdatesSurface*): Settings, or Settings opened from the
     * product-updates prompt. The plain tick changes as it always did. With
     * the email field, an address that can't be used (the sdk's
     * ProductUpdatesEmailProblem) leaves the tick off and says why; one that
     * can goes with its consent.
     */
    func setProductUpdates(_ checked: Bool, surface: String) {
        guard productUpdates?.showsEmail == true else {
            canReceiveProductUpdates = checked
            return
        }
        guard !isUpdatingAccountPreferences, checked != canReceiveProductUpdates else {
            return
        }
        if checked {
            let problem = SdkProductUpdatesEmailProblem(productUpdatesEmail)
            if !problem.isEmpty {
                productUpdatesErrorMessage = Self.productUpdatesErrorText(problem)
                return
            }
        }
        sendProductUpdates(checked, email: checked ? productUpdatesEmail : "", surface: surface)
    }

    /// "Send the link again": the tick on again with the address that waits
    /// for its confirmation. The server limits how often, and says so.
    func resendProductUpdatesConfirmation(surface: String) {
        guard let view = productUpdates, view.pendingConfirmation, !isUpdatingAccountPreferences else {
            return
        }
        sendProductUpdates(true, email: view.email, surface: surface)
    }

    /// The email row's change. The tick shows it while it is on its way, and
    /// can't be turned meanwhile; a change that does not reach the server
    /// puts the tick back.
    private func sendProductUpdates(_ checked: Bool, email: String, surface: String) {
        let previousValue = canReceiveProductUpdates
        isUpdatingAccountPreferences = true
        preferencesRequestCount += 1
        productUpdatesErrorMessage = nil
        setCanReceiveProductUpdates(checked)

        let args = SdkNewProductUpdatesSetArgs(
            checked,
            email,
            surface,
            ClientEvents.platform,
            ClientEvents.appVersion,
            ClientEvents.locale
        )

        Task {
            do {
                let result = try await setPreferences(args)
                finishChange(result, checked: checked, previousValue: previousValue)
            } catch(let error) {
                print("[\(domain)] error updating product updates: \(error.localizedDescription)")
                setCanReceiveProductUpdates(previousValue)
                productUpdatesErrorMessage = Self.productUpdatesErrorText(SdkProductUpdatesEmailErrorFailed)
            }
            isUpdatingAccountPreferences = false
        }
    }

    /// The plain tick's change, which goes with no address.
    func updateAccountPreferences(_ allowUpdates: Bool, previousValue: Bool? = nil) {
        
        if (isUpdatingAccountPreferences) {
            setCanReceiveProductUpdates(previousValue ?? lastSavedCanReceiveProductUpdates)
            return
        }
        
        isUpdatingAccountPreferences = true
        preferencesRequestCount += 1

        let args = SdkNewProductUpdatesSetArgs(
            allowUpdates,
            "",
            SdkProductUpdatesSurfaceSettings,
            ClientEvents.platform,
            ClientEvents.appVersion,
            ClientEvents.locale
        )
        
        Task {
         
            do {
                
                let result = try await setPreferences(args)
                    
                finishChange(result, checked: allowUpdates, previousValue: previousValue ?? lastSavedCanReceiveProductUpdates)
                isUpdatingAccountPreferences = false
                
            } catch(let error) {
                
                print("[\(domain)] error updating account preferences: \(error.localizedDescription)")
                
                setCanReceiveProductUpdates(previousValue ?? lastSavedCanReceiveProductUpdates)
                isUpdatingAccountPreferences = false
                // the toggle silently snapped back to its saved value — tell the user why
                saveErrorMessage = String(localized: "Couldn't update your preferences. Please try again.")
            }
            
        }
        
    }
    
    /**
     * A change's answer, for either row: the row built again from the
     * preferences it carries. An answer without them (a server that predates
     * the email opt-in, which never shows the email row) leaves the tick as
     * sent, or back where it was when refused, and the email row is read
     * back. Then the refusal's words: under the field when the row shows
     * one, the plain tick's snackbar otherwise.
     */
    private func finishChange(_ result: SdkAccountPreferencesSetResult, checked: Bool, previousValue: Bool) {
        let errorCode = SdkProductUpdatesSetResultError(result)
        if let preferences = result.preferences {
            applyPreferences(preferences)
        } else {
            if errorCode.isEmpty {
                lastSavedCanReceiveProductUpdates = checked
            } else {
                setCanReceiveProductUpdates(previousValue)
            }
            if productUpdates?.showsEmail == true {
                fetchAccountPreferences()
            }
        }

        let message = Self.productUpdatesErrorText(errorCode)
        if productUpdates?.showsEmail == true {
            productUpdatesErrorMessage = message
        } else if message != nil {
            saveErrorMessage = String(localized: "Couldn't update your preferences. Please try again.")
        }
    }

    /// The words for a refusal (SdkProductUpdatesEmailError*). None for
    /// email_login: the network signs in with an email now, and the row
    /// built again is its plain tick.
    private static func productUpdatesErrorText(_ errorCode: String) -> String? {
        switch errorCode {
        case "", SdkProductUpdatesEmailErrorEmailLogin:
            return nil
        case SdkProductUpdatesEmailErrorEmpty:
            return String(localized: "Enter your email address to turn this on.")
        case SdkProductUpdatesEmailErrorInvalid:
            return String(localized: "Enter a valid email address.")
        case SdkProductUpdatesEmailErrorRateLimited:
            return String(localized: "We've sent several links already. Try again later.")
        default:
            return String(localized: "Couldn't save. Check your connection and try again.")
        }
    }

    /// GET /preferences: Settings' read, and the product-updates prompt's
    /// (Reengagement).
    static func fetchPreferences(api: SdkApi?) async throws -> SdkAccountPreferencesGetResult {
        try await withCheckedThrowingContinuation { continuation in

            let callback = GetAccountPreferencesCallback { result, err in

                if let err = err {
                    continuation.resume(throwing: err)
                    return
                }

                guard let result = result else {
                    continuation.resume(throwing: NSError(domain: "AccountPreferencesViewModel", code: 0, userInfo: [NSLocalizedDescriptionKey: "AccountPreferencesGetCallback result is nil"]))
                    return
                }

                continuation.resume(returning: result)
            }

            guard let api else {
                continuation.resume(throwing: NSError(domain: "AccountPreferencesViewModel", code: 0, userInfo: [NSLocalizedDescriptionKey: "API not available"]))
                return
            }
            api.accountPreferencesGet(callback)
        }
    }

    /// POST /preferences/set-preferences.
    private func setPreferences(_ args: SdkAccountPreferencesSetArgs?) async throws -> SdkAccountPreferencesSetResult {
        try await withCheckedThrowingContinuation { continuation in

            let callback = UpdateAccountPreferencesCallback { result, err in

                if let err = err {
                    continuation.resume(throwing: err)
                    return
                }

                guard let result = result else {
                    continuation.resume(throwing: NSError(domain: "AccountPreferencesViewModel", code: 0, userInfo: [NSLocalizedDescriptionKey: "UpdateAccountPreferencesCallback result is nil"]))
                    return
                }

                continuation.resume(returning: result)
            }

            guard let api = self.api else {
                continuation.resume(throwing: NSError(domain: "AccountPreferencesViewModel", code: 0, userInfo: [NSLocalizedDescriptionKey: "API not available"]))
                return
            }
            api.accountPreferencesUpdate(args, callback: callback)
        }
    }

}
