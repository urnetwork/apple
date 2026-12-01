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
//  the proxy shares only then. This screen shows the proxy's status through
//  the device rpc and passes the owner's actions on.
//

import SwiftUI
import URnetworkSdk

struct HotspotProxyView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    @StateObject private var store = HotspotProxyStore()

    var body: some View {

        ScrollView {

            VStack(alignment: .leading, spacing: 24) {

                VStack(alignment: .leading, spacing: 16) {

                    UrSwitchToggle(
                        isOn: Binding(
                            get: { store.status.enabled },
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

                if store.status.enabled {

                    statusLine

                    ForEach(store.status.endpoints) { endpoint in
                        copyRow(label: "HTTP proxy", value: "\(endpoint.host):\(endpoint.httpPort)")
                        copyRow(label: "SOCKS5 proxy", value: "\(endpoint.host):\(endpoint.socksPort)")
                    }

                    if !store.status.username.isEmpty {
                        copyRow(label: "Username", value: store.status.username)
                        copyRow(label: "Password", value: store.status.password)
                    }

                    VStack(alignment: .leading, spacing: 12) {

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
                            style: .outlineSecondary,
                            enabled: store.canRegenerate
                        )

                        Text("A new password disconnects the devices using the old one.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)

                    }

                }

            }
            .padding()
            .tabletReadableColumn()

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            attach()
        }
        // the device is replaced on a sign-in and on a reconnect: follow it
        .onChange(of: deviceManager.device.map(ObjectIdentifier.init)) { _ in
            attach()
        }
        .onDisappear {
            store.reset()
        }
    }

    private func attach() {
        if let device = deviceManager.device {
            store.setup(device)
        } else {
            store.reset()
        }
    }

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

    /// A label over a value that copies on tap.
    private func copyRow(label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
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
            .padding(12)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

/// One address the proxy listens on, as the screen draws it.
struct HotspotProxyEndpointModel: Equatable, Identifiable {
    let interfaceName: String
    let host: String
    let httpPort: Int
    let socksPort: Int
    let httpProxyUrl: String
    let socksProxyUrl: String

    var id: String {
        "\(interfaceName) \(host)"
    }

    init(_ endpoint: SdkHotspotProxyEndpoint) {
        interfaceName = endpoint.interfaceName
        host = endpoint.host
        httpPort = endpoint.httpPort
        socksPort = endpoint.socksPort
        httpProxyUrl = endpoint.httpProxyUrl
        socksProxyUrl = endpoint.socksProxyUrl
    }
}

/// The proxy's status, as the screen draws it.
struct HotspotProxyStatusModel: Equatable {
    /// the device process runs a proxy; false before a device, and with a
    /// device process too old to have one
    var available: Bool = false
    var enabled: Bool = false
    var listening: Bool = false
    /// one of the SdkHotspotProxyError ids, empty for none
    var errorId: String = ""
    var username: String = ""
    var password: String = ""
    var endpoints: [HotspotProxyEndpointModel] = []

    init() {}

    init(_ status: SdkHotspotProxyStatus) {
        available = status.available
        enabled = status.enabled
        listening = status.listening
        errorId = status.errorId
        username = status.username
        password = status.password
        if let list = status.endpoints {
            for i in 0..<list.len() {
                if let endpoint = list.get(i) {
                    endpoints.append(HotspotProxyEndpointModel(endpoint))
                }
            }
        }
    }

    /// The details another device needs, as proxy urls with the credentials:
    /// the same text in every language, since tools read them.
    var connectionDetails: String {
        endpoints.flatMap { [$0.httpProxyUrl, $0.socksProxyUrl] }.joined(separator: "\n")
    }
}

private class HotspotProxyStatusChangeListener: NSObject, SdkHotspotProxyStatusChangeListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func hotspotProxyStatusChanged() {
        callback()
    }
}

/**
 * The hotspot proxy of one device, for the screen. The status is read through
 * the device at setup and again on each change the device tells, which
 * includes the extension starting and stopping with the VPN. The owner's
 * actions go to the device off the main thread, since the extension binds or
 * closes the proxy's listeners before it answers.
 */
@MainActor
class HotspotProxyStore: ObservableObject {

    @Published private(set) var status = HotspotProxyStatusModel()
    @Published private(set) var hasDevice = false

    private var device: SdkDeviceRemote?
    private var statusSub: SdkSubProtocol?
    // advanced by every reset: a report from a retired listener changes
    // nothing, after the next setup too
    private var generation = 0

    /// the switch works with a device whose process has a proxy
    var canChange: Bool {
        hasDevice && status.available
    }

    /// new credentials need the running proxy: they disconnect its devices
    var canRegenerate: Bool {
        canChange && status.errorId != SdkHotspotProxyErrorNotRunning
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        hasDevice = true
        let generation = self.generation
        // `AddHotspotProxyStatusChangeListener` binds as `add(_:)`: the
        // selector names the listener type, which swift strips
        statusSub = device.add(HotspotProxyStatusChangeListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.load()
            }
        })
        // the listener only reports changes; seed with the current status
        load()
    }

    /// Closes the subscription and drops the device and its status.
    func reset() {
        generation += 1
        statusSub?.close()
        statusSub = nil
        device = nil
        hasDevice = false
        status = HotspotProxyStatusModel()
    }

    func setEnabled(_ enabled: Bool) {
        guard let device, status.enabled != enabled else {
            return
        }
        // shown at once; the device's status follows
        status.enabled = enabled
        DispatchQueue.global(qos: .userInitiated).async {
            device.setHotspotProxyEnabled(enabled)
        }
    }

    func regenerateCredentials() {
        guard let device else {
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            device.regenerateHotspotProxyCredentials()
        }
    }

    private func load() {
        guard let status = device?.getHotspotProxyStatus() else {
            return
        }
        let model = HotspotProxyStatusModel(status)
        guard model != self.status else {
            return
        }
        self.status = model
    }
}
