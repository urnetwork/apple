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
//  preferences after it, and the row is built again from them.
//
//  The "Send me earnings emails" row below it (EarningsEmailRow) is the
//  sdk's AccountPreferencesViewController's, opened on the device: the
//  controller reads the setting, takes one change at a time and answers each
//  through its listener, and the model publishes the row as the controller
//  has it. The controller's reads take the preferences as well; the
//  product-updates row still reads its own. Main actor only.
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

/// Hears each change of the sdk's earnings email row: on an sdk thread, or on
/// the caller's for the change it starts.
private class EarningsEmailViewChangeListener: NSObject, SdkEarningsEmailViewListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func earningsEmailViewChanged(_ view: SdkEarningsEmailView?, errorCode: String?) {
        callback()
    }
}

/// The sdk's EarningsEmailView as plain data, with the last change's error.
struct EarningsEmailViewInfo: Equatable {
    // draw the row
    var shown = false
    // the switch: the server's setting, which moves only with its answer
    var checked = false
    // a change is on its way; the switch waits for its answer
    var updating = false
    // the last change's error (SdkEarningsEmailError*), "" for none
    var errorCode = ""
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
    
    /// The earnings email row, as the sdk's controller has it: not drawn
    /// until the setting is read.
    @Published private(set) var earningsEmail = EarningsEmailViewInfo()

    @Published var isUpdatingAccountPreferences: Bool = false
    @Published private(set) var saveErrorMessage: String?

    func clearSaveErrorMessage() {
        // called from the settings view's observer of this value
        guard saveErrorMessage != nil else { return }
        saveErrorMessage = nil
    }

    let domain = "AccountPreferencesViewModel"
    
    var api: SdkApi?
    
    // the device the preferences controller is opened on, and closed with
    private let device: SdkDeviceRemote?
    // the sdk's preferences controller, for the earnings email row
    private let preferencesController: SdkAccountPreferencesViewController?
    private var earningsEmailSub: SdkSubProtocol?

    init(api: SdkApi?, device: SdkDeviceRemote?) {
        self.api = api
        self.device = device
        self.preferencesController = device?.openAccountPreferencesViewController()
        self.fetchAccountPreferences()
        self.startEarningsEmail()
    }
    
    deinit {
        earningsEmailSub?.close()
        if let preferencesController, let device {
            preferencesController.stop()
            device.close(preferencesController)
        }
    }

    /// Settings came on screen: the preferences and the earnings email
    /// setting are read again, and an older refusal's words go.
    func settingsAppeared() {
        productUpdatesErrorMessage = nil
        if !earningsEmail.errorCode.isEmpty {
            earningsEmail.errorCode = ""
        }
        fetchAccountPreferences()
        preferencesController?.refresh()
    }

    /// Reads the preferences again, as when the app comes back to the front
    /// while Settings shows: the address's confirmation lands outside the
    /// app, and so does the earnings email's unsubscribe link.
    func refresh() {
        fetchAccountPreferences()
        preferencesController?.refresh()
    }

    /// Draws the earnings email row from the controller, at once and on each
    /// change it hears, and starts the controller's first reads.
    private func startEarningsEmail() {
        guard let preferencesController else {
            return
        }
        // each change, heard on an sdk thread, is drawn on the main thread
        // from the row as it is by then
        earningsEmailSub = preferencesController.add(EarningsEmailViewChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.drawEarningsEmail()
                }
            }
        })
        drawEarningsEmail()
        preferencesController.start()
    }

    /// Publishes the earnings email row as the controller has it now, when it
    /// changed.
    private func drawEarningsEmail() {
        guard let preferencesController else {
            return
        }
        let view = preferencesController.getEarningsEmailView()
        let earningsEmail = EarningsEmailViewInfo(
            shown: view?.shown ?? false,
            checked: view?.checked ?? false,
            updating: view?.updating ?? false,
            errorCode: preferencesController.getEarningsEmailError()
        )
        if earningsEmail != self.earningsEmail {
            self.earningsEmail = earningsEmail
        }
    }

    /// The person turned the earnings email switch. The sdk takes the change
    /// only while the row is drawn and no change is on its way; the switch
    /// shows the change on its way at once, and moves with the server's
    /// answer.
    func setEarningsEmail(_ checked: Bool) {
        preferencesController?.updateEarningsEmail(checked)
        drawEarningsEmail()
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
                productUpdatesErrorMessage = await endFailedChange(
                    error, sent: args, previousValue: previousValue,
                    failed: Self.productUpdatesErrorText(SdkProductUpdatesEmailErrorFailed) ?? ""
                )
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
                
                // the toggle silently snapped back to its saved value — tell the user why
                saveErrorMessage = await endFailedChange(
                    error, sent: args, previousValue: previousValue ?? lastSavedCanReceiveProductUpdates,
                    failed: String(localized: "Couldn't update your preferences. Please try again.")
                )
                isUpdatingAccountPreferences = false
            }
            
        }
        
    }
    
    /// Ends a change whose call failed, and answers its line, nil for one that
    /// is in force. It may be although its answer was lost, so the preferences
    /// are read again and the row shows what the server keeps, as the sdk's
    /// AccountPreferencesViewController does for the other apps.
    private func endFailedChange(
        _ error: Error, sent: SdkAccountPreferencesSetArgs?, previousValue: Bool, failed: String
    ) async -> String? {
        let line = apiFailureText(
            error,
            failed: failed,
            outcomeUnknown: String(localized: "We couldn't confirm the change. This shows what's saved.")
        )
        guard ApiFailure.of(error)?.outcomeUnknown == true,
              let preferences = try? await Self.fetchPreferences(api: api) else {
            setCanReceiveProductUpdates(previousValue)
            return line
        }
        applyPreferences(preferences)
        guard let sent, let view = productUpdates, view.checked == sent.productUpdates else {
            return line
        }
        let isSame = sent.productUpdatesEmail.isEmpty
            || view.email.caseInsensitiveCompare(sent.productUpdatesEmail) == .orderedSame
        return isSame ? nil : line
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
