//
//  BittensorWalletSignView.swift
//  URnetwork
//
//  The screens of a BittensorWalletConnector: the wallet chooser (Talisman,
//  TAO.com, WalletConnect), the manual form (the challenge to sign, the coldkey address and
//  the pasted signature) and the browser hand-off. Used by sign-in and by the
//  Earnings coldkey sheet.
//

import SwiftUI
import URnetworkSdk
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct BittensorWalletSignView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var connector: BittensorWalletConnector
    /// a wallet was picked in the chooser
    let onChoose: (String) -> Void
    let onCancel: () -> Void
    /// ur.io's Earnings page signs this request too, so the manual form names
    /// it as another way
    var signsOnSite = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.l) {
            switch connector.stage {

            case .idle, .choosing:
                Text("Choose your Bittensor wallet")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                ForEach(BittensorWallet.walletIds, id: \.self) { walletId in
                    UrButton(
                        text: LocalizedStringKey(BittensorWallet.displayName(walletId)),
                        action: {
                            onChoose(walletId)
                        },
                        style: .secondary,
                        accessibilityIdentifier: "bittensor.wallet.\(walletId)"
                    )
                    if walletId == SdkBittensorWalletWalletConnect {
                        Text("Nova, Nightly and other WalletConnect wallets")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity)
                    } else if BittensorWallet.transport(walletId, platform: BittensorWallet.platform) == SdkBittensorWalletTransportManual {
                        // no way to sign here directly: say so up front
                        Text("Sign manually")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity)
                    }
                }
                cancelButton

            case .requestingChallenge:
                HStack(spacing: KitSpace.m) {
                    ProgressView()
                    Text("Connecting to wallet...")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                cancelButton

            case .awaitingBrowser(let walletId):
                HStack(alignment: .top, spacing: KitSpace.m) {
                    ProgressView()
                    if walletId == SdkBittensorWalletWalletConnect {
                        Text("Continue in your browser: scan the code with your wallet app, or open the wallet on this device.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    } else {
                        Text("Continue in your browser and approve the request in the \(BittensorWallet.displayName(walletId)) extension.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                }
                cancelButton

            case .manualSignature(let walletId, let message):
                manualForm(walletId: walletId, message: message)

            case .failed(let errorText):
                HStack(alignment: .top, spacing: KitSpace.m) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(themeManager.currentTheme.dangerColor)
                    Text(verbatim: errorText)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                UrButton(text: "Retry", action: {
                    connector.presentChooser()
                })
                cancelButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func manualForm(walletId: String, message: String) -> some View {
        // no wallet window comes on this path: say so before the steps, and what
        // works when the wallet has no way to sign a pasted message
        Text("No wallet window opens for this. You sign the message yourself, then paste the signature below.")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)

        if signsOnSite {
            Text("If your wallet can't sign a pasted message, go back and choose WalletConnect (Nova and others), or sign at ur.io/app/account/earnings in a computer's browser.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }

        Text("Sign this message with the \(BittensorWallet.displayName(walletId)) wallet that holds your coldkey, then paste the address and the signature below.")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)

        Text("Message to sign")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
        Text(verbatim: message)
            .font(themeManager.currentTheme.kitCodeFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        Button(action: {
            copyToPasteboard(message)
        }) {
            Label("Copy", systemImage: "doc.on.doc")
                .font(themeManager.currentTheme.secondaryBodyFont)
        }
        .buttonStyle(.plain)
        .foregroundColor(themeManager.currentTheme.textMutedColor)

        TextField("", text: $connector.manualAddress, prompt: Text("Enter a Bittensor address"))
            .textFieldStyle(.roundedBorder)
            .font(themeManager.currentTheme.kitCodeFont)
            .autocorrectionDisabled()
            .disabled(connector.addressLocked)
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif

        Text("Signature")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
        TextField("", text: $connector.manualSignature, prompt: Text("Paste the 0x… signature"))
            .textFieldStyle(.roundedBorder)
            .font(themeManager.currentTheme.kitCodeFont)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif

        if let manualError = connector.manualError {
            Text(verbatim: manualError)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.dangerColor)
        }

        UrButton(
            text: "Continue",
            action: {
                if let submit = connector.captureManualSubmission() {
                    Task { await submit() }
                }
            },
            enabled: !connector.manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !connector.manualSignature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        cancelButton
    }

    private var cancelButton: some View {
        Button(action: {
            connector.cancel()
            onCancel()
        }) {
            Text("Cancel")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
