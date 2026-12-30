//
//  ExtendersView.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

/**
 * Account > Extenders (EXTENDER.md K6).
 *
 * The three values of the active network space — the extender dns name, the
 * gossip url and the manual bootstrap hosts — plus its bootstrap DNS-over-HTTPS
 * servers, the share and import actions of K7, the reset of E7 behind a
 * confirmation, and the legacy single private extender behind Advanced.
 *
 * Empty fields mean the derived default and show it as a placeholder, so
 * clearing a box is how a user goes back to it. Saving restarts the space's
 * network client and node in place; on iOS the tunnel extension picks the
 * values up at its next start, which the screen says.
 */
struct ExtendersView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    @StateObject private var store = ExtenderSettingsStore()
    @StateObject private var controlDohStore = ControlDohSettingsStore()

    @State private var advancedExpanded: Bool = false
    @State private var presentedSheet: ExtenderSheet? = nil

    private enum ExtenderSheet: String, Identifiable {
        case share
        case `import`

        var id: String { rawValue }
    }

    var body: some View {

        ScrollView {

            VStack(alignment: .leading, spacing: KitSpace.xl) {

                VStack(alignment: .leading, spacing: KitSpace.l) {

                    UrLabel(text: "Extender settings")

                    UrTextField(
                        text: $store.fields.dnsName,
                        label: "Extender DNS name",
                        placeholder: defaultPlaceholder(store.placeholders.dnsName),
                        supportingText: nil,
                        isEnabled: store.changing == nil,
                        disableCapitalization: true
                    )

                    UrTextField(
                        text: $store.fields.gossipUrl,
                        label: "Gossip URL",
                        placeholder: defaultPlaceholder(store.placeholders.gossipUrl),
                        supportingText: nil,
                        isEnabled: store.changing == nil,
                        disableCapitalization: true
                    )

                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        UrLabel(text: "Extender hosts")
                        UrTextEditor(text: $store.fields.hostsText, enabled: store.changing == nil)
                        Text("One hostname or IP address per line. These are added to the discovered extenders.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    UrButton(
                        text: "Save",
                        action: save,
                        enabled: store.loaded && changeOffered,
                        isProcessing: store.changing == .save
                    )
                    .accessibilityIdentifier("acceptance.extenders.save")

                    #if os(iOS)
                    // the packet tunnel extension reads these at its next
                    // start, so a running tunnel keeps what it started with
                    Text("The tunnel uses new extender settings the next time it connects.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                    #endif

                }

                Divider()
                    .background(themeManager.currentTheme.borderBaseColor)

                /**
                 * The servers the space resolves its own names through ahead
                 * of the default DoH servers. They save on their own, and are
                 * off whenever the settings above are (no device to edit).
                 */
                ControlDohSettingsSection(
                    store: controlDohStore,
                    enabled: store.loaded && controlDohStore.loaded && store.changing == nil
                )

                Divider()
                    .background(themeManager.currentTheme.borderBaseColor)

                VStack(alignment: .leading, spacing: KitSpace.m) {

                    UrButton(
                        text: "Share extenders",
                        action: { presentedSheet = .share },
                        style: .secondary,
                        leadingSystemImage: "qrcode"
                    )

                    UrButton(
                        text: "Import extenders",
                        action: { presentedSheet = .import },
                        style: .secondary,
                        enabled: changeOffered,
                        leadingSystemImage: "qrcode.viewfinder",
                        isProcessing: store.changing == .importShare
                    )

                    // back to a fresh install's extenders (E7): what the user
                    // added is removed and what was learned is cleared, so it
                    // asks first
                    UrButton(
                        text: "Reset extenders",
                        action: { store.requestResetExtenders() },
                        style: .secondary,
                        enabled: store.loaded && changeOffered,
                        leadingSystemImage: "arrow.counterclockwise",
                        isProcessing: store.resettingExtenders
                    )

                }

                Divider()
                    .background(themeManager.currentTheme.borderBaseColor)

                /**
                 * The legacy single private extender. It overrides every
                 * discovered extender while it is set, which is why it is
                 * behind a disclosure and says so.
                 */
                DisclosureGroup(isExpanded: $advancedExpanded) {

                    VStack(alignment: .leading, spacing: KitSpace.l) {

                        Spacer().frame(height: KitSpace.xs)

                        UrLabel(text: "Private extender")

                        Text("A private extender replaces every discovered extender. Leave it empty to use discovery.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)

                        UrTextField(
                            text: $store.privateExtender.ip,
                            label: "IP address",
                            placeholder: "IP address",
                            supportingText: nil,
                            isEnabled: store.changing == nil,
                            disableCapitalization: true
                        )

                        UrTextField(
                            text: $store.privateExtender.secret,
                            label: "Secret",
                            placeholder: "Secret",
                            supportingText: nil,
                            isEnabled: store.changing == nil,
                            disableCapitalization: true
                        )

                    }

                } label: {
                    Text("Advanced")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                .tint(themeManager.currentTheme.textMutedColor)

            }
            .padding(KitSpace.l)
            .tabletReadableColumn()

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            // an import that a closed screen left running may replace the
            // space's bootstrap DoH servers at its end
            store.setup(deviceManager, earlierChangeEnded: { controlDohStore.reload() })
            controlDohStore.setup(deviceManager.networkSpace)
        }
        .onDisappear {
            store.reset()
        }
        .sheetOffTheFold(item: $presentedSheet) { sheet in
            Group {
                switch sheet {
                case .share:
                    ShareExtendersView(store: store)
                case .import:
                    ImportExtendersView(
                        store: store,
                        // an import with settings may have replaced the
                        // space's bootstrap DoH servers
                        onImported: { controlDohStore.reload() }
                    )
                }
            }
            .environmentObject(ThemeManager.sheet)
            .environmentObject(snackbarManager)
        }
        .confirmationDialog(
            "Reset extenders",
            isPresented: $store.confirmingResetExtenders,
            titleVisibility: .visible
        ) {
            Button("Reset extenders", role: .destructive) {
                Task {
                    await resetExtenders()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the extenders you added and clears everything learned about extenders, which are then discovered again from scratch.")
        }
    }

    /// The placeholder of an empty field: the default that applies when the
    /// field is left empty (K6). A space that derives nothing shows nothing.
    private func defaultPlaceholder(_ value: String) -> LocalizedStringKey {
        value.isEmpty ? "" : "Default: \(value)"
    }

    /// One change of the space at a time: an extender change or a save of the
    /// bootstrap DoH servers holds the other's buttons.
    private var changeOffered: Bool {
        store.changing == nil && !controlDohStore.saving
    }

    /// The save's outcome shows also when the screen has closed meanwhile.
    private func save() {
        let store = self.store
        let snackbarManager = self.snackbarManager
        Task {
            guard let saved = await store.save() else {
                return
            }
            snackbarManager.showSnackbar(
                message: saved
                    ? String(localized: "Extender settings saved")
                    : String(localized: "Something went wrong. Please try again later.")
            )
        }
    }

    private func resetExtenders() async {
        if await store.resetExtenders() {
            snackbarManager.showSnackbar(message: String(localized: "Extenders reset"))
        }
    }
}
