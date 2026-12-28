//
//  ProductUpdatesRow.swift
//  URnetwork
//
//  "Send me product updates" in account Settings, on iOS and macOS. What the
//  row shows is the sdk's (AccountPreferencesViewModel, through
//  SdkNewProductUpdatesView). A network that signs in with an email keeps the
//  plain tick. One with no email login (seed phrase, wallet, guest) gets an
//  email field under the tick, the consent line under the field, and the
//  address's state: waiting for its confirmation, with "Send the link
//  again", or confirmed. The tick's label and the consent line together are
//  the consent the server records with the address (the sdk's
//  ProductUpdatesConsentTextVersion), so neither is reworded, hidden or cut
//  short. The field can be edited only while the tick is off: to change the
//  address, turn the tick off, edit, turn it on.
//
//  The one-time product-updates prompt's Open Settings lands on this row
//  (ProductUpdatesPromptLanding).
//

import SwiftUI
import URnetworkSdk

struct ProductUpdatesRow: View {

    /// The row's place in the Settings forms, to scroll to.
    static let scrollId = "settings.productUpdates"

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var model: AccountPreferencesViewModel
    // where a tick turned on now counts as turned on
    // (SdkProductUpdatesSurface*)
    let surface: String

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {

            tick

            if let row = model.productUpdates, row.showsEmail {
                emailBlock(row)
            }

        }
        // a refusal, and a new state of the address, are read out
        .onChange(of: model.productUpdatesErrorMessage) { message in
            if let message {
                Self.announce(message)
            }
        }
        .onChange(of: statusText) { text in
            if let text {
                Self.announce(text)
            }
        }
    }

    @ViewBuilder
    private var tick: some View {
        #if os(iOS)
        UrSwitchToggle(isOn: isOn, isEnabled: !model.isUpdatingAccountPreferences) {
            label
        }
        #else
        Toggle(isOn: isOn) {
            label
        }
        .disabled(model.isUpdatingAccountPreferences)
        #endif
    }

    /// The tick through the model, which checks the email row's address
    /// before it turns on.
    private var isOn: Binding<Bool> {
        Binding(
            get: { model.canReceiveProductUpdates },
            set: { model.setProductUpdates($0, surface: surface) }
        )
    }

    private var label: some View {
        Text("Send me product updates")
            .font(themeManager.currentTheme.bodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
    }

    /// The field, the consent line, the address's state and a refusal's
    /// words, in that order.
    @ViewBuilder
    private func emailBlock(_ row: SdkProductUpdatesView) -> some View {

        TextField("Email", text: $model.productUpdatesEmail)
            .textFieldStyle(.roundedBorder)
            .productUpdatesEmailEntry()
            // while the tick is on it shows the address on file
            .disabled(model.canReceiveProductUpdates || model.isUpdatingAccountPreferences)

        Text("We'll email product news and tips to this address once you confirm it from the link we send. Unsubscribe anytime.")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)

        if let statusText {
            Text(verbatim: statusText)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }

        if row.pendingConfirmation {
            Button(action: {
                model.resendProductUpdatesConfirmation(surface: surface)
            }) {
                Text("Send the link again")
                    .font(themeManager.currentTheme.secondaryBodyFont)
            }
            // in a Form row only its own label takes the tap
            .buttonStyle(.borderless)
            .disabled(model.isUpdatingAccountPreferences)
        }

        if let errorMessage = model.productUpdatesErrorMessage {
            Text(verbatim: errorMessage)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.dangerColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The address's state: waiting for its confirmation, or confirmed; nil
    /// otherwise, and for the plain tick.
    private var statusText: String? {
        guard let row = model.productUpdates, row.showsEmail else {
            return nil
        }
        if row.pendingConfirmation {
            return String(localized: "Check \(row.email) and tap the link to confirm. Nothing is sent until you do.")
        }
        if row.confirmed {
            return String(localized: "Product updates go to \(row.email).")
        }
        return nil
    }

    /// Reads a line out to a screen reader; EarningsEmailRow's too.
    static func announce(_ message: String) {
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: message)
        #elseif os(macOS)
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
        #endif
    }
}

/**
 * The product-updates prompt's Open Settings, landing on Settings
 * (DeepLinkRouter.openProductUpdatesSettings): the form scrolls to the row,
 * and a tick turned on in this visit counts as turned on from the prompt. On
 * the Settings forms of iOS and macOS, inside their ScrollViewReader.
 */
struct ProductUpdatesPromptLanding: ViewModifier {

    @EnvironmentObject var deepLinkRouter: DeepLinkRouter

    let proxy: ScrollViewProxy
    @Binding var surface: String

    func body(content: Content) -> some View {
        content
            .onReceive(deepLinkRouter.$pendingProductUpdatesRow) { pending in
                guard pending, deepLinkRouter.consumeProductUpdatesRow() else {
                    return
                }
                surface = SdkProductUpdatesSurfacePrompt
                // after the screen's first layout
                DispatchQueue.main.async {
                    withAnimation {
                        proxy.scrollTo(ProductUpdatesRow.scrollId, anchor: .center)
                    }
                }
            }
    }
}

extension View {
    /// Settings' landing for the product-updates prompt
    /// (ProductUpdatesPromptLanding).
    func productUpdatesPromptLanding(proxy: ScrollViewProxy, surface: Binding<String>) -> some View {
        modifier(ProductUpdatesPromptLanding(proxy: proxy, surface: surface))
    }
}

private extension View {
    /// An email address field: the email keyboard, no autocorrection or
    /// capitals, and the platform's email autofill (macOS 14 and later).
    @ViewBuilder
    func productUpdatesEmailEntry() -> some View {
        #if os(iOS)
        self
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        if #available(macOS 14.0, *) {
            self
                .textContentType(.emailAddress)
                .autocorrectionDisabled()
        } else {
            self
                .autocorrectionDisabled()
        }
        #endif
    }
}
