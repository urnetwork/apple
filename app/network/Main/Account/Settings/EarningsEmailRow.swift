//
//  EarningsEmailRow.swift
//  URnetwork
//
//  "Send me earnings emails" in account Settings, on iOS and macOS, below
//  "Send me product updates" (ProductUpdatesRow). After each epoch a network
//  earned in, the server emails its earnings to the network's email login;
//  the email's one-click unsubscribe link turns it off, and this switch turns
//  it on again, or off (owner, 2026-12-09). What the row shows is the sdk's
//  (AccountPreferencesViewModel, from the AccountPreferencesViewController's
//  EarningsEmailView): drawn only for a network that signs in with an email,
//  the switch as the server last answered, and waiting while a change is on
//  its way. A change that does not reach the server leaves the switch where
//  it was and says so under it.
//

import SwiftUI
import URnetworkSdk

struct EarningsEmailRow: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var model: AccountPreferencesViewModel

    var body: some View {
        if model.earningsEmail.shown {

            #if os(macOS)
            // the macOS card's divider from the row above, drawn only with
            // the row
            Spacer().frame(height: KitSpace.l)
            Divider()
            Spacer().frame(height: KitSpace.l)
            #endif

            VStack(alignment: .leading, spacing: KitSpace.s) {

                toggle

                if let errorText {
                    Text(verbatim: errorText)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.dangerColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

            }
            // a failed change is read out
            .onChange(of: errorText) { text in
                if let text {
                    ProductUpdatesRow.announce(text)
                }
            }
        }
    }

    @ViewBuilder
    private var toggle: some View {
        #if os(iOS)
        UrSwitchToggle(isOn: isOn, isEnabled: !model.earningsEmail.updating) {
            label
        }
        #else
        Toggle(isOn: isOn) {
            label
        }
        .disabled(model.earningsEmail.updating)
        #endif
    }

    /// The switch shows the sdk's row only: a turn goes to the sdk, and the
    /// switch moves with the server's answer.
    private var isOn: Binding<Bool> {
        Binding(
            get: { model.earningsEmail.checked },
            set: { model.setEarningsEmail($0) }
        )
    }

    private var label: some View {
        Text("Send me earnings emails")
            .font(themeManager.currentTheme.bodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
    }

    /// The words for the last change's error: only a change that did not
    /// reach the server has any. With no email login the row hides instead.
    private var errorText: String? {
        guard model.earningsEmail.errorCode == SdkEarningsEmailErrorFailed else {
            return nil
        }
        return String(localized: "Couldn't save. Check your connection and try again.")
    }
}
