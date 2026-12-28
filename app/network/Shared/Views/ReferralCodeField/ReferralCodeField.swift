//
//  ReferralCodeField.swift
//  URnetwork
//
//  The always-visible, optional referral code field at sign-up (support inbox
//  1698), as the Windows sign-up shows it above Continue. It used to sit
//  behind a faint "Add referral code" button under Continue that opened a
//  sheet, and invitees missed it. Shared by the create-network and instant
//  account screens.
//
//  The field's rule is the sdk's ReferralCodeEntry (owner 2026-12-08: "Fix
//  now, through the SDK"): it normalizes the code, checks it once it is left
//  unedited, drops a stale answer, and decides the code network create
//  carries. This draws its snapshot.
//

import Foundation
import SwiftUI
import URnetworkSdk

/// Hears each change of the sdk's referral code field, on an sdk thread.
private class ReferralCodeEntryChangeListener: NSObject, SdkReferralCodeEntryListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func referralCodeEntryChanged(_ snapshot: SdkReferralCodeEntrySnapshot?) {
        callback()
    }
}

/**
 * The field's text and the sdk's verdict on it, one per create form. Each
 * edit goes to the sdk entry (setCode); the entry closes when the form's
 * view model goes.
 */
@MainActor
final class ReferralCodeEntry: ObservableObject {

    @Published var code: String = "" {
        didSet {
            entry?.setCode(code)
        }
    }

    /// the sdk's verdict on the code (SdkReferralCodeVerdict*)
    @Published private(set) var verdict: String = SdkReferralCodeVerdictUnchecked

    private let entry: SdkReferralCodeEntry?
    private var sub: SdkSubProtocol?

    /// `entry`: the sdk's field on the api with no session yet
    /// (UrApiServiceProtocol.newReferralCodeEntry); nil draws an unchecked
    /// field that carries no code.
    init(entry: SdkReferralCodeEntry?) {
        self.entry = entry
        // each change, heard on an sdk thread, is drawn on the main thread
        // from the field as it is by then
        sub = entry?.add(ReferralCodeEntryChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.readSnapshot()
                }
            }
        })
        readSnapshot()
    }

    deinit {
        sub?.close()
        entry?.close()
    }

    /// The code network create carries, the sdk's CreateCode: nil for none.
    /// Read from the sdk as the create starts, so an edit just made counts.
    var createCode: String? {
        guard let createCode = entry?.getSnapshot()?.createCode, !createCode.isEmpty else {
            return nil
        }
        return createCode
    }

    /// The server accepted the code: the gold chip shows.
    var isApplied: Bool {
        verdict == SdkReferralCodeVerdictValid
    }

    var supportingText: LocalizedStringKey {
        switch verdict {
        case SdkReferralCodeVerdictCheckFailed:
            // no verdict: the code still goes with create, where the server
            // checks it, so the line is a neutral note and not an error
            return "Couldn't check this code. It will be checked when you create your network."
        case SdkReferralCodeVerdictCapped:
            return "This code has been used up"
        case SdkReferralCodeVerdictInvalid:
            return "This code is not valid"
        default:
            return ""
        }
    }

    var validationState: ValidationState {
        switch verdict {
        case SdkReferralCodeVerdictChecking:
            return .validating
        case SdkReferralCodeVerdictValid:
            return .valid
        case SdkReferralCodeVerdictInvalid, SdkReferralCodeVerdictCapped:
            return .invalid
        default:
            return .notChecked
        }
    }

    /// Checks the code now (Return on the keyboard, a code a link filled in).
    func checkNow() {
        entry?.checkNow()
    }

    private func readSnapshot() {
        guard let snapshot = entry?.getSnapshot() else {
            return
        }
        if snapshot.verdict != verdict {
            verdict = snapshot.verdict
        }
    }
}

/// The optional referral code field above Continue, with the gold chip once
/// the server accepts the code.
struct ReferralCodeFieldView: View {

    @ObservedObject var entry: ReferralCodeEntry
    var isEnabled: Bool = true
    var accessibilityIdentifier: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            UrTextField(
                text: $entry.code,
                label: "Referral code (optional)",
                placeholder: "Enter a bonus referral code",
                supportingText: entry.supportingText,
                isEnabled: isEnabled,
                validationState: entry.validationState,
                submitLabel: .done,
                onSubmit: {
                    entry.checkNow()
                },
                disableCapitalization: true,
                accessibilityIdentifier: accessibilityIdentifier,
                disableAutocorrection: true
            )

            if entry.isApplied {

                Spacer().frame(height: KitSpace.l)

                ReferralAppliedChip()
            }
        }
    }
}
