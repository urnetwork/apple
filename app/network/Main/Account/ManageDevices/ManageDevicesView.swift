//
//  ManageDevicesView.swift
//  URnetwork
//
//  The device list ("Manage devices"): the network's devices and hosted
//  proxies, this device first, each other one removable after a confirmation.
//  Removing one frees its slot of the plan's devices connected at once, and
//  the sdk then adds this device again (ManageDevicesStore). Pushed from
//  Settings, and in a sheet (ManageDevicesSheet) from the client limit notice,
//  the Pro features notice and a sign-in the limit refused. While the
//  network's hosted proxies hold SOCKS or WireGuard without Pro, the list
//  says so above its rows (ProFeaturesPrompt), and while a hosted proxy's try
//  to send email over SMTP port 25 left the network a warning, the list says
//  that too (HostedSmtpWarningNotice).
//

import SwiftUI
import URnetworkSdk

struct ManageDevicesView: View {

    @EnvironmentObject var themeManager: ThemeManager

    @StateObject private var store: ManageDevicesStore
    @State private var search = ""
    /// why the list opened, above it; nil from Settings
    private let message: String?
    /// the Pro features notice's Get Pro: the app's upgrade sheet. Nil for a
    /// sign-in the limit refused, which has no Get Pro: the purchase needs a
    /// signed-in device (ContentView)
    private let openUpgrade: (() -> Void)?

    init(store: @escaping @autoclosure () -> ManageDevicesStore, message: String? = nil, openUpgrade: (() -> Void)? = nil) {
        _store = StateObject(wrappedValue: store())
        self.message = message
        self.openUpgrade = openUpgrade
    }

    var body: some View {
        // "Last seen" moves on while the screen shows
        TimelineView(.periodic(from: .now, by: 30)) { context in
            devicesList(now: context.date)
        }
        .onAppear {
            store.start()
        }
        .modifier(ManageDevicesSearch(isShown: store.state.showsSearch, text: $search))
        .onChange(of: search) { text in
            store.search(text)
        }
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: {
                    store.refresh()
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(store.state.loading)
                .help("Refresh")
                .accessibilityLabel("Refresh")
            }
        }
        #endif
        .confirmationDialog(
            "Remove this device?",
            isPresented: Binding(
                get: { store.confirmation != nil },
                set: { presented in
                    if !presented {
                        store.cancelRemove()
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: store.confirmation
        ) { device in
            Button(role: .destructive) {
                store.confirmRemove(device)
            } label: {
                Text("Remove")
            }
            // Cancel is the default: Return and Escape both cancel on macOS
            Button(role: .cancel) {
                store.cancelRemove()
            } label: {
                Text("Cancel")
            }
            #if os(macOS)
            .keyboardShortcut(.defaultAction)
            #endif
        } message: { device in
            Text(verbatim: String(format: String(localized: "%@ will be signed out."), ManageDevicesLabels.title(device)))
        }
    }

    private func devicesList(now: Date) -> some View {
        let state = store.state
        return List {
            Section {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if let message {
                        Text(verbatim: message)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                    Text("Each connected device or proxy uses a slot of your plan. Remove one you no longer use to free its slot.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .fixedSize(horizontal: false, vertical: true)
                .listRowBackground(Color.clear)
            }

            // the network's hosted proxies hold SOCKS or WireGuard without
            // Pro: said here as long as that lasts, whatever the user did
            // with the main screen's notice
            if let prompt = state.proFeaturesPrompt {
                Section {
                    proFeaturesNotice(prompt)
                }
            }

            // a hosted proxy tried to send email: said here while the sdk
            // shows the warning
            if let warning = state.smtpWarning {
                Section {
                    smtpWarningNotice(warning)
                }
            }

            if store.connecting {
                Section {
                    HStack(spacing: KitSpace.s) {
                        KitSpinner(isInline: true)
                        Text("Connecting this device…")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }
                    .accessibilityIdentifier("acceptance.manageDevices.connecting")
                }
            }

            if state.signInRequired {
                // only a new sign-in, through the app's own flow, helps
                stateRow {
                    VStack(spacing: KitSpace.m) {
                        Text("Sign in again to manage devices.")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .multilineTextAlignment(.center)
                        AccountSignInButton { store.refresh() }
                    }
                }
            } else if !state.loaded {
                if state.loadFailed && !state.loading {
                    stateRow {
                        loadFailed()
                    }
                } else {
                    stateRow {
                        KitSpinner()
                    }
                }
            } else {
                if state.loadFailed && !state.loading {
                    Section {
                        loadFailed()
                    }
                }
                if let failed = ManageDevicesLabels.removal(state) {
                    Section {
                        Label {
                            Text(verbatim: failed)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                    }
                }
                if state.newestDevicesOnly {
                    Section {
                        Text("You have too many devices and providers to list them all. These are your newest devices; providers aren't shown.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                            .listRowBackground(Color.clear)
                            .accessibilityIdentifier("acceptance.manageDevices.newestOnly")
                    }
                }
                if state.showsSearch {
                    Section {
                        filters(state)
                        if let line = ManageDevicesLabels.matches(state) {
                            Text(verbatim: line)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                if let line = ManageDevicesLabels.empty(state) {
                    stateRow {
                        Text(verbatim: line)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .multilineTextAlignment(.center)
                    }
                }
                Section {
                    ForEach(state.devices) { device in
                        deviceRow(device, removing: state.removingClientId, now: now)
                            .onAppear {
                                if state.hasMore, device.id == state.devices.last?.id {
                                    store.loadMore()
                                }
                                // this device stays first, whatever part
                                // of the others is here
                                if state.hasBefore, state.devices.prefix(2).contains(where: { $0.id == device.id }) {
                                    store.loadBefore()
                                }
                            }
                    }
                    if state.loadingMore {
                        HStack {
                            Spacer(minLength: 0)
                            KitSpinner(isInline: true)
                            Spacer(minLength: 0)
                        }
                    } else if state.loadMoreFailed {
                        VStack(spacing: KitSpace.m) {
                            Text("Couldn't load more devices.")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                            Button("Try again") {
                                store.loadMore()
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .refreshable {
            store.refresh()
        }
        #elseif os(macOS)
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
    }

    private func filters(_ state: ManageDevicesState) -> some View {
        KitSegmented(
            label: String(localized: "Manage devices"),
            options: [
                KitOption(id: SdkManageDevicesFilterAll, label: ManageDevicesLabels.all(state)),
                KitOption(id: SdkManageDevicesFilterConnected, label: ManageDevicesLabels.connected(state)),
            ],
            selection: Binding(get: { state.filterId }, set: { store.filter($0) })
        )
        .accessibilityIdentifier("acceptance.manageDevices.filter")
    }

    /// The main screen's Pro features words, with its Get Pro where the app
    /// can sell Pro, and no close: the list says it while it holds.
    private func proFeaturesNotice(_ prompt: ProFeaturesPrompt) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text(prompt.title)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityIdentifier("acceptance.manageDevices.proFeatures.title")
            Text(prompt.body)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityIdentifier("acceptance.manageDevices.proFeatures.notice")
            ProFeaturesProxyNeedsLink(prompt: prompt)
            if let openUpgrade {
                UrButton(
                    text: "Get Pro",
                    action: openUpgrade,
                    style: .secondary,
                    accessibilityIdentifier: "acceptance.manageDevices.proFeatures.upgrade"
                )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, KitSpace.xs)
    }

    /// The SMTP warning's words, with no action: the user stops the app or
    /// tool that sent the email.
    private func smtpWarningNotice(_ warning: HostedSmtpWarningNotice) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Label {
                Text(warning.title)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .accessibilityIdentifier("acceptance.manageDevices.smtpWarning.title")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            Text(warning.body)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityIdentifier("acceptance.manageDevices.smtpWarning.notice")
            Text(warning.repeatBody)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityIdentifier("acceptance.manageDevices.smtpWarning.repeat")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, KitSpace.xs)
    }

    private func loadFailed() -> some View {
        VStack(spacing: KitSpace.m) {
            Text("Couldn't load your devices.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .multilineTextAlignment(.center)
            Button(action: {
                store.refresh()
            }) {
                Text("Try again")
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// A state shown in place of the rows, inside the list so a pull still
    /// refreshes.
    private func stateRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack {
            Spacer(minLength: 0)
            content()
            Spacer(minLength: 0)
        }
        .padding(.vertical, KitSpace.xl)
        .listRowBackground(Color.clear)
    }

    private func deviceRow(_ device: ManagedDeviceItem, removing: String?, now: Date) -> some View {
        HStack(alignment: .center, spacing: KitSpace.m) {
            Image(systemName: device.proxy ? "network" : "laptopcomputer.and.iphone")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: ManageDevicesLabels.title(device))
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                let detail = ManageDevicesLabels.detail(device, now: now)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            if !device.thisDevice {
                if removing == device.id {
                    KitSpinner(isInline: true)
                } else {
                    Button(action: {
                        store.requestRemove(device)
                    }) {
                        Text("Remove")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(removing == nil ? themeManager.currentTheme.dangerColor : themeManager.currentTheme.textMutedColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(removing != nil)
                    .accessibilityIdentifier("acceptance.manageDevices.remove")
                }
            }
        }
        .padding(.vertical, KitSpace.xs)
    }
}

/// The search field of a list too long to look through.
private struct ManageDevicesSearch: ViewModifier {
    let isShown: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isShown {
            content.searchable(text: $text, prompt: Text("Search devices"))
        } else {
            content
        }
    }
}

/// The words of a row, and of the list's counts.
enum ManageDevicesLabels {

    private static let separator = " · "

    static func all(_ state: ManageDevicesState) -> String {
        state.countsMore
            ? String(localized: "All (over \(state.totalCount))") : String(localized: "All (\(state.totalCount))")
    }

    static func connected(_ state: ManageDevicesState) -> String {
        state.countsMore
            ? String(localized: "Connected (over \(state.connectedCount))")
            : String(localized: "Connected (\(state.connectedCount))")
    }

    /// How many the search found, nil for no search and where it found none.
    static func matches(_ state: ManageDevicesState) -> String? {
        guard !state.search.isEmpty, state.emptyId == SdkManageDevicesEmptyNone else {
            return nil
        }
        return state.countsMore
            ? String(localized: "Over \(state.matchCount) devices match")
            : String(localized: "\(state.matchCount) devices match")
    }

    /// Why the device that was to be removed is still listed, nil for no such
    /// device.
    static func removal(_ state: ManageDevicesState) -> String? {
        switch state.errorId {
        case SdkManageDevicesErrorRemoveFailed:
            return String(localized: "Couldn't remove the device. Try again.")
        // another person's device, whose removal this one couldn't sign for the Team
        case SdkManageDevicesErrorRemoveUnsigned:
            return String(localized: "The device wasn’t removed. It isn’t yours, and this device couldn’t confirm the removal. Try again, or ask an Owner or Admin.")
        default:
            return nil
        }
    }

    /// Why there are no rows, nil where there are some.
    static func empty(_ state: ManageDevicesState) -> String? {
        switch state.emptyId {
        case SdkManageDevicesEmptyNoMatch:
            return String(localized: "No device matches “\(state.search)”.")
        case SdkManageDevicesEmptyNoneConnected:
            return String(localized: "No device is connected.")
        case SdkManageDevicesEmptyNoDevices:
            return String(localized: "This network has no devices.")
        default:
            return nil
        }
    }

    /// The device's name, else what it is.
    static func title(_ device: ManagedDeviceItem) -> String {
        if !device.name.isEmpty {
            return device.name
        }
        return device.proxy ? String(localized: "Hosted proxy") : String(localized: "Unknown device")
    }

    /// "This device · 18.5 iPhone 16 · Connected", or "Last seen 5m ago".
    static func detail(_ device: ManagedDeviceItem, now: Date, format: SessionTimeFormat = SessionTimeFormat()) -> String {
        var parts: [String] = []
        if device.thisDevice {
            parts.append(String(localized: "This device"))
        }
        if device.proxy && !device.name.isEmpty {
            parts.append(String(localized: "Hosted proxy"))
        }
        if !device.spec.isEmpty {
            parts.append(device.spec)
        }
        if device.connected {
            parts.append(String(localized: "Connected"))
        } else if 0 < device.lastSeenTime {
            let lastSeen = Date(timeIntervalSince1970: TimeInterval(device.lastSeenTime) / 1000)
            parts.append(String(format: String(localized: "Last seen %@"), format.lastUsed(lastSeen, now: now)))
        }
        return parts.joined(separator: separator)
    }
}

/// The device list in a sheet: from the client limit notice and the Pro
/// features notice, and from a sign-in the limit refused.
struct ManageDevicesSheet: View {

    @EnvironmentObject var themeManager: ThemeManager

    private let makeStore: () -> ManageDevicesStore
    private let message: String?
    private let openUpgrade: (() -> Void)?
    private let dismiss: () -> Void

    init(store: @escaping @autoclosure () -> ManageDevicesStore, message: String? = nil, openUpgrade: (() -> Void)? = nil, dismiss: @escaping () -> Void) {
        self.makeStore = store
        self.message = message
        self.openUpgrade = openUpgrade
        self.dismiss = dismiss
    }

    var body: some View {
        NavigationStack {
            ManageDevicesView(store: makeStore(), message: message, openUpgrade: openUpgrade)
                .navigationTitle("Manage devices")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action: dismiss) {
                            Text("Done")
                        }
                        .accessibilityIdentifier("acceptance.manageDevices.done")
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: KitSpace.dialogWide, minHeight: 520)
        #endif
    }
}
