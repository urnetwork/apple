//
//  HotspotProxyView.swift
//  URnetwork
//
//  Settings > Hotspot proxy: the devices on this device's hotspot (iPhone and
//  iPad: Personal Hotspot; Mac: Internet Sharing) use URnetwork through an
//  HTTP or SOCKS5 proxy here. The sdk runs the proxy in the packet tunnel
//  extension, next to the device (sdk hotspot_proxy.go), and decides
//  everything that keeps it safe: off until the owner turns it on, listening
//  only on the hotspot's private address, the generated credentials on every
//  request, and the tunnel only. The extension runs while the VPN is on, so
//  the proxy shares only then.
//
//  While it is on, the screen shows the devices using it, as a phone's
//  hotspot screen does (sdk PROXY-DEVICES.md): Connected devices with their
//  count, a row each that opens the device's sheet (Rename, and Disconnect,
//  which asks first and blocks the device until Allow), the session's Data
//  usage, Blocked devices with Allow, and Notify when a device joins, which
//  says so while the system blocks the app's notifications. A tap on a join
//  notification opens the screen on its device, shown first and marked until
//  seen. The sdk's ProxyViewController is the screen's model
//  (HotspotProxyStore); what shows when is HotspotProxyDevices.swift.
//

import SwiftUI
import URnetworkSdk

struct HotspotProxyView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @Environment(\.presentationActive) private var presentationActive

    @StateObject private var store = HotspotProxyStore()

    var body: some View {

        ScrollView {

            VStack(alignment: .leading, spacing: KitSpace.xl) {

                VStack(alignment: .leading, spacing: KitSpace.l) {

                    UrSwitchToggle(
                        isOn: Binding(
                            get: { store.proxySwitch.on },
                            set: { store.setEnabled($0) }
                        ),
                        isEnabled: store.canChange
                    ) {
                        Text("Share with hotspot devices")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }

                    explanation
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)

                }

                if store.proxySwitch.on {

                    statusLine

                    ForEach(store.status.endpoints) { endpoint in
                        copyRow(label: "HTTP proxy", value: "\(endpoint.host):\(endpoint.httpPort)")
                        copyRow(label: "SOCKS5 proxy", value: "\(endpoint.host):\(endpoint.socksPort)")
                    }

                    if !store.status.username.isEmpty {
                        copyRow(label: "Username", value: store.status.username)
                        copyRow(label: "Password", value: store.status.password)
                    }

                    VStack(alignment: .leading, spacing: KitSpace.m) {

                        if store.status.listening {
                            UrButton(
                                text: "Copy connection details",
                                action: {
                                    copy(store.status.connectionDetails)
                                },
                                style: .secondary,
                                leadingSystemImage: "doc.on.doc"
                            )
                        }

                        UrButton(
                            text: "New password",
                            action: store.regenerateCredentials,
                            style: .secondary,
                            enabled: store.canRegenerate
                        )

                        Text("A new password disconnects the devices using the old one.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)

                    }

                }

                let screen = store.screen
                if screen.sectionsShown {
                    devicesSections(screen)
                }

            }
            .padding(KitSpace.l)
            .tabletReadableColumn()

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            store.setPresentationActive(presentationActive)
            attach()
        }
        // the device is replaced on a sign-in and on a reconnect: follow it
        .onChange(of: deviceManager.device.map(ObjectIdentifier.init)) { _ in
            attach()
        }
        .onChange(of: presentationActive) { active in
            store.setPresentationActive(active)
        }
        // back from the system's notification settings: the controller hears
        // the permission again, and answers the notify switch's line
        .onReceive(NotificationCenter.default.publisher(for: Self.didBecomeActive)) { _ in
            store.reportSystemNotifications()
        }
        // a join notification tapped while the screen shows: its device first.
        // It stays marked for the showing in which the screen showed it: the
        // sdk controller clears it as the screen stops (the presentation
        // going inactive) or closes (the screen going away), not this view
        .onReceive(HotspotProxyLinks.shared.$pendingLink) { link in
            if link != nil {
                store.openPendingLink()
            }
        }
        .onDisappear {
            store.reset()
        }
        .sheet(
            item: Binding(
                get: { store.deviceSheet.device },
                set: { device in
                    if device == nil {
                        store.dismissDevice()
                    }
                }
            )
        ) { device in
            HotspotProxyDeviceSheetView(store: store, device: device)
                .environmentObject(themeManager)
                #if os(macOS)
                .modifier(SheetDismissal())
                #endif
        }
    }

    private func attach() {
        if let device = deviceManager.device {
            store.setup(device)
        } else {
            store.reset()
        }
    }

    /// The app came back to the front.
    #if os(iOS)
    private static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #else
    private static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #endif

    /// Who can use the proxy: the phone's Personal Hotspot, or the Mac's
    /// hotspot and Internet Sharing.
    private var explanation: Text {
        #if os(iOS)
        Text("Devices on your Personal Hotspot can use URnetwork through an HTTP or SOCKS5 proxy on this device. Their traffic goes only through URnetwork, so nothing is shared while you are disconnected.")
        #else
        Text("Devices on this computer's hotspot or Internet sharing can use URnetwork through an HTTP or SOCKS5 proxy on this computer. Their traffic goes only through URnetwork, so nothing is shared while you are disconnected.")
        #endif
    }

    /// What keeps the proxy from listening, if anything.
    @ViewBuilder
    private var statusLine: some View {
        switch store.status.errorId {
        case SdkHotspotProxyErrorNoHotspot:
            waitingForHotspot
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        case SdkHotspotProxyErrorNotRunning:
            Text("Connect URnetwork to start sharing.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        case SdkHotspotProxyErrorListenFailed:
            UrInlineErrorText(message: String(localized: "The proxy could not start on your hotspot. Another app may be using its ports."))
        default:
            EmptyView()
        }
    }

    private var waitingForHotspot: Text {
        #if os(iOS)
        // the hotspot's address exists only once a device has joined
        Text("Turn on Personal Hotspot and connect a device to start sharing.")
        #else
        Text("Turn on a hotspot or Internet sharing on this computer to start sharing.")
        #endif
    }

    // MARK: The devices

    /// Connected devices, Data usage, Blocked devices and the notify switch.
    @ViewBuilder
    private func devicesSections(_ screen: HotspotProxyDevicesScreen) -> some View {

        // how long each device has been connected moves on while it shows
        TimelineView(.periodic(from: .now, by: 30)) { context in
            connectedDevices(screen, nowMillis: Int64(context.date.timeIntervalSince1970 * 1000))
        }

        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text("Data usage")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            Text(verbatim: screen.dataUsage)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
        }
        .accessibilityElement(children: .combine)

        if screen.blockedShown {
            blockedDevices(screen)
        }

        VStack(alignment: .leading, spacing: KitSpace.s) {
            UrSwitchToggle(
                isOn: Binding(
                    get: { store.notifySwitch.on },
                    set: { store.setNotifyOnJoin($0) }
                ),
                isEnabled: screen.notifySwitchEnabled
            ) {
                Text("Notify when a device joins")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }

            Text("Get a notification when a device starts using your proxy.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)

            // on, with the system blocking the app's notifications (the
            // controller's answer): the join would show nowhere
            if screen.notificationsBlockedShown(notifyOn: store.notifySwitch.on) {
                Text("Notifications are off for URnetwork. Turn them on in Settings to be told when a device joins.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    openNotificationSettings()
                } label: {
                    Text("Open Settings")
                        .font(themeManager.currentTheme.bodyFont)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    /// The system's notification settings for the app: on iPhone and iPad the
    /// app's own page in Settings, on the Mac System Settings > Notifications
    /// at the app.
    private func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        let bundleId = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleId)") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func connectedDevices(_ screen: HotspotProxyDevicesScreen, nowMillis: Int64) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {

            HStack(alignment: .firstTextBaseline) {
                Text("Connected devices")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Spacer()
                deviceCount(screen.count)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .accessibilityElement(children: .combine)

            if screen.emptyShown {
                Text("No devices connected")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            // the device a link named first, marked
            ForEach(screen.connectedRows) { device in
                deviceRow(device, row: HotspotProxyDeviceRow(device, nowMillis: nowMillis), actionsAvailable: screen.actionsAvailable, focused: screen.isFocused(device.id))
            }
        }
    }

    private func deviceCount(_ count: HotspotProxyDeviceCount) -> Text {
        switch count {
        case .count(let count):
            return Text(verbatim: "\(count)")
        case .full(let count, let max):
            return Text("\(count) of \(max) devices")
        }
    }

    /// The device's name over its address, how long it has been connected and
    /// its data; its rate on the right while it moves data. A tap opens its
    /// sheet while the actions are available.
    private func deviceRow(_ device: HotspotProxyDeviceModel, row: HotspotProxyDeviceRow, actionsAvailable: Bool, focused: Bool) -> some View {
        HStack(alignment: .center, spacing: KitSpace.m) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: row.title)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: row.subtitle)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                Text(verbatim: row.usage)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            Spacer(minLength: 0)

            if let rate = row.rate {
                VStack(alignment: .trailing, spacing: KitSpace.xs) {
                    Text(verbatim: rate.up)
                    Text(verbatim: rate.down)
                }
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .monospacedDigit()
            }

            if actionsAvailable {
                Image(systemName: "chevron.right")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityHidden(true)
            }
        }
        .padding(KitSpace.m)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))
        .overlay(focusMark(focused))
        .contentShape(Rectangle())
        .onTapGesture {
            store.openDevice(device)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(actionsAvailable ? .isButton : [])
    }

    /// The devices disconnected until Allow, and that a block is on the address.
    private func blockedDevices(_ screen: HotspotProxyDevicesScreen) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {

            Text("Blocked devices")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            ForEach(screen.blockedRows) { blocked in
                HStack(alignment: .center, spacing: KitSpace.m) {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        Text(verbatim: blocked.displayName)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(verbatim: blocked.address)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .accessibilityElement(children: .combine)

                    Spacer(minLength: 0)

                    Button {
                        store.allow(blocked)
                    } label: {
                        Text("Allow")
                            .font(themeManager.currentTheme.bodyFont)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!screen.actionsAvailable)
                }
                .padding(KitSpace.m)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))
                .overlay(focusMark(screen.isFocused(blocked.id)))
            }

            Text("A blocked device that gets a new address can connect again.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The mark of the row a join notification's link named.
    @ViewBuilder
    private func focusMark(_ focused: Bool) -> some View {
        if focused {
            RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous)
                .stroke(ThemePalette.accentMarkColor, lineWidth: 2)
        }
    }

    // MARK: Copy

    /// A label over a value that copies on tap.
    private func copyRow(label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(label)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            HStack {
                Text(verbatim: value)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .textSelection(.enabled)

                Spacer()

                Image(systemName: "doc.on.doc")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .accessibilityLabel("Copy")
            }
            .padding(KitSpace.m)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture {
                copy(value)
            }
            .accessibilityAddTraits(.isButton)
        }
    }

    private func copy(_ value: String) {
        #if os(iOS)
        UIPasteboard.general.string = value
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        #endif
        snackbarManager.showSnackbar(message: String(localized: "Copied!"))
    }
}

/**
 * A connected device's sheet: its name, its address (and its host name when
 * the name is the owner's), a field for the owner's name for it, Rename, and
 * Disconnect, which asks first. The confirmation names the device as the sheet
 * opened on it; only its Disconnect disconnects (HotspotProxyDeviceSheet).
 */
struct HotspotProxyDeviceSheetView: View {

    @EnvironmentObject var themeManager: ThemeManager

    @ObservedObject var store: HotspotProxyStore
    let device: HotspotProxyDeviceModel

    @State private var label: String

    init(store: HotspotProxyStore, device: HotspotProxyDeviceModel) {
        self.store = store
        self.device = device
        _label = State(initialValue: device.label)
    }

    /// each device has its own
    private var draftName: String {
        "\(SheetDraftName.hotspotDeviceName).\(device.address)"
    }

    private func rename() {
        #if os(macOS)
        SheetDrafts.shared.clear(draftName)
        #endif
        store.renameDevice(label)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: KitSpace.l) {

                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        Text(verbatim: device.displayName)
                            .font(themeManager.currentTheme.titleCondensedFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                        Text(verbatim: device.address)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                        if !device.hostName.isEmpty && device.hostName != device.displayName {
                            Text(verbatim: device.hostName)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                        }
                    }
                    .textSelection(.enabled)

                    TextField(text: $label, prompt: Text(verbatim: device.hostName.isEmpty ? device.address : device.hostName)) {
                        Text("Rename")
                    }
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit(rename)
                    .keepsSheetDraft($label, as: draftName)

                    UrButton(
                        text: "Rename",
                        action: rename,
                        style: .secondary
                    )

                    Button(role: .destructive) {
                        store.requestDisconnect()
                    } label: {
                        Text("Disconnect")
                            .font(themeManager.currentTheme.toolbarTitleFont)
                            .foregroundColor(themeManager.currentTheme.dangerColor)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .stroke(themeManager.currentTheme.dangerColor, lineWidth: 1)
                    )
                }
                .padding(KitSpace.l)
            }
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        store.dismissDevice()
                    } label: {
                        Text("Cancel")
                    }
                }
            }
            .confirmationDialog(
                Text("Disconnect \(device.displayName)? It can't reconnect until you allow it."),
                isPresented: Binding(
                    get: { store.deviceSheet.confirming },
                    set: { presented in
                        if !presented {
                            store.cancelDisconnect()
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: device
            ) { presented in
                Button(role: .destructive) {
                    store.confirmDisconnect(presented)
                } label: {
                    Text("Disconnect")
                }
                // Cancel is the default: Return and Escape both cancel on macOS
                Button(role: .cancel) {
                    store.cancelDisconnect()
                } label: {
                    Text("Cancel")
                }
                #if os(macOS)
                .keyboardShortcut(.defaultAction)
                #endif
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: 380, minHeight: 340)
        #endif
    }
}
