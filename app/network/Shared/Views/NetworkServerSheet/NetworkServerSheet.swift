//
//  NetworkServerSheet.swift
//  URnetwork
//
//  "Change Network API" sheet - lets the user point the app at a different
//  network domain (self-hosted or alternate) instead of the official
//  bringyour.com, or enter explicit API/connect url overrides. Available on
//  both iOS and macOS (unlike the Solana wallet sign-in flow, which is
//  iOS-only). Ported from Android's `NetworkServerSelector.kt`.
//
//  The VLESS row opens the VLESS settings of the active network space, so a
//  VLESS server can be set before signing in. The bootstrap DNS-over-HTTPS
//  row does the same for the servers the space resolves its own names
//  through: where the default DoH servers are blocked (mainland China), a
//  fresh install cannot sign in without them.
//

import SwiftUI

struct NetworkServerSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    // the VLESS and bootstrap DoH editors edit the space the device manager
    // has active
    @EnvironmentObject var deviceManager: DeviceManager
    @StateObject private var viewModel: ViewModel
    @State private var presentVlessSettings = false
    @State private var presentControlDohSettings = false
    #if os(macOS)
    @State private var isApplied = false
    #endif

    var currentApiUrl: String
    var currentConnectUrl: String
    var managerAvailable: Bool
    var onApply: (_ hostName: String, _ apiUrl: String, _ connectUrl: String) -> Bool
    var dismiss: () -> Void

    init(
        initialHostName: String,
        currentApiUrl: String,
        currentConnectUrl: String,
        configuredApiUrl: String,
        configuredConnectUrl: String,
        managerAvailable: Bool,
        onApply: @escaping (_ hostName: String, _ apiUrl: String, _ connectUrl: String) -> Bool,
        dismiss: @escaping () -> Void
    ) {
        self._viewModel = .init(wrappedValue: .init(
            initialHostName: initialHostName,
            configuredApiUrl: configuredApiUrl,
            configuredConnectUrl: configuredConnectUrl
        ))
        self.currentApiUrl = currentApiUrl
        self.currentConnectUrl = currentConnectUrl
        self.managerAvailable = managerAvailable
        self.onApply = onApply
        self.dismiss = dismiss
    }

    var body: some View {
        #if os(iOS)
        // with the VLESS row the sheet is taller than a small iPhone
        ScrollView {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        VStack(alignment: .leading) {

            Spacer().frame(height: KitSpace.xl)

            HStack {
                Text("Change Network API")
                    .font(themeManager.currentTheme.toolbarTitleFont)

                Spacer()

                #if os(macOS)
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                #endif
            }

            Spacer().frame(height: KitSpace.s)

            Text("Choose the network domain used by the app. Leave the API and connect URLs blank to derive them from the domain.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            Spacer().frame(height: KitSpace.l)

            Text("Current API: \(currentApiUrl)")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            Text("Current connect: \(currentConnectUrl)")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            Spacer().frame(height: KitSpace.xl)

            UrTextField(
                text: $viewModel.hostName,
                label: "Network domain",
                placeholder: LocalizedStringKey(viewModel.officialHostName),
                supportingText: "Example: bringyour.com or your custom domain.",
                isEnabled: managerAvailable
            )
            .keepsSheetDraft($viewModel.hostName, as: SheetDraftName.networkServerHost)

            Spacer().frame(height: KitSpace.l)

            UrTextField(
                text: $viewModel.apiUrl,
                label: "API URL (optional)",
                placeholder: LocalizedStringKey(viewModel.derivedApiUrl),
                supportingText: "Leave blank to derive from the network domain.",
                isEnabled: managerAvailable
            )
            .keepsSheetDraft($viewModel.apiUrl, as: SheetDraftName.networkServerApi)

            Spacer().frame(height: KitSpace.l)

            UrTextField(
                text: $viewModel.connectUrl,
                label: "Connect URL (optional)",
                placeholder: LocalizedStringKey(viewModel.derivedConnectUrl),
                supportingText: "Use wss:// for secure custom connect servers.",
                isEnabled: managerAvailable
            )
            .keepsSheetDraft($viewModel.connectUrl, as: SheetDraftName.networkServerConnect)

            if viewModel.showInsecureEndpointWarning {
                Spacer().frame(height: KitSpace.m)
                Text("Warning: one or more custom endpoints are not using HTTPS/WSS. Traffic may be unencrypted.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
            }

            Spacer().frame(height: KitSpace.xl)

            UrButton(
                text: "Use default network",
                action: {
                    let (hostName, apiUrl, connectUrl) = viewModel.resetToDefault()
                    apply(hostName: hostName, apiUrl: apiUrl, connectUrl: connectUrl)
                },
                style: .secondary,
                enabled: managerAvailable
            )

            Spacer().frame(height: KitSpace.m)

            UrButton(
                text: "Apply Network API",
                action: {
                    apply(hostName: viewModel.hostName, apiUrl: viewModel.apiUrl, connectUrl: viewModel.connectUrl)
                },
                enabled: managerAvailable
            )

            if !managerAvailable {
                Spacer().frame(height: KitSpace.m)
                UrInlineErrorText(message: "Network manager unavailable")
            }

            if let statusMessage = viewModel.statusMessage {
                Spacer().frame(height: KitSpace.m)
                Text(statusMessage)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            Spacer().frame(height: KitSpace.xl)

            Divider()

            Spacer().frame(height: KitSpace.m)

            /**
             * The VLESS settings save on their own, to the space that is
             * active now; Apply Network API does not touch them.
             */
            Button(action: {
                presentVlessSettings = true
            }) {
                HStack {
                    Text("VLESS")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!managerAvailable)

            Spacer().frame(height: KitSpace.m)

            /**
             * The bootstrap DoH servers save on their own too, to the space
             * that is active now; Apply Network API does not touch them.
             */
            Button(action: {
                presentControlDohSettings = true
            }) {
                HStack {
                    Text("Bootstrap DNS-over-HTTPS servers")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!managerAvailable)

            Spacer()
        }
        .padding(.horizontal, KitSpace.m)
        .padding(.vertical, KitSpace.xl)
        #if os(macOS)
        // not in apply: Use default network changes the fields too, and that
        // change is kept as a draft after apply returns
        .onDisappear {
            if isApplied {
                SheetDrafts.shared.clear(
                    SheetDraftName.networkServerHost,
                    SheetDraftName.networkServerApi,
                    SheetDraftName.networkServerConnect
                )
            }
        }
        #endif
        .sheetOffTheFold(isPresented: $presentVlessSettings) {
            StatsSheetContainer(title: "VLESS") {
                VlessSettingsView()
            }
            .environmentObject(ThemeManager.sheet)
            .environmentObject(deviceManager)
        }
        .sheetOffTheFold(isPresented: $presentControlDohSettings) {
            StatsSheetContainer(title: "Bootstrap DNS-over-HTTPS servers") {
                ControlDohSettingsView()
            }
            .environmentObject(ThemeManager.sheet)
            .environmentObject(deviceManager)
        }
    }

    private func apply(hostName: String, apiUrl: String, connectUrl: String) {
        let normalizedHost = NetworkServerUtils.normalizeNetworkHost(hostName)
        guard !normalizedHost.isEmpty else {
            viewModel.setStatusMessage("Enter a network domain")
            return
        }

        let normalizedApiUrl = NetworkServerUtils.normalizeApiUrl(apiUrl)
        let normalizedConnectUrl = NetworkServerUtils.normalizeConnectUrl(connectUrl)

        let applied = onApply(normalizedHost, normalizedApiUrl, normalizedConnectUrl)
        if applied {
            #if os(macOS)
            isApplied = true
            #endif
            viewModel.setStatusMessage("Switched to \(normalizedHost)")
            dismiss()
        } else {
            viewModel.setStatusMessage("Network manager unavailable")
        }
    }
}
