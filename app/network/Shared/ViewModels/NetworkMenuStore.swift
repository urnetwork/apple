//
//  NetworkMenuStore.swift
//  URnetwork
//
//  The network in the menu bar extra's menu (owner, 2026-12-01: "can the
//  desktop menu bar apps show the peer clients and active listeners on the
//  network in the menu, similar to the tailscale menu bar apps?"): this
//  device, the network's other devices and whether each is online, and the
//  network's listeners (sidecar DESIGN-UI.md D1 to D3).
//
//  The sdk decides all of it (network_menu_view_controller.go): what is
//  listed, in what order, what a row copies, and when anything is read. It
//  reads the devices when the menu opens, at most once a minute, and every
//  minute while the menu stays open, never while it is closed. The listeners
//  are sidecar's, which the sdk reads from ur daemon while the sidecar's shell
//  is open for the sign-in (SidecarShell); until then the menu has no
//  listeners section. This store mirrors the controller's
//  snapshots on the main actor in plain values, and tells it when the menu
//  opens and closes. A row's click copies its text; the menu changes nothing.
//
//  macOS only: the menu bar extra is the menu.
//

#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import URnetworkSdk

/// One device of the network in the menu.
struct NetworkMenuDeviceRow: Identifiable, Equatable {
    let id: String
    let name: String
    /// the platform the device's spec names ("macOS", "Android"); empty when
    /// it names none
    let platform: String
    let online: Bool
    /// what a click copies (the sdk's choice: the client id today)
    let copyText: String

    /// "Laptop — macOS", or the name alone
    var label: String {
        platform.isEmpty ? name : "\(name) — \(platform)"
    }
}

/// One listener of the network in the menu: an entry of sidecar's list.
struct NetworkMenuListenerRow: Identifiable, Equatable {
    let id: String
    /// what a client dials: ip:port, a tls name:port, or a socket name
    let address: String
    /// the listing device's words for it; may be empty
    let listenerDescription: String
    /// sidecar's badge for this device (SdkNetworkMenuBadge...)
    let badge: String
    /// the rule the badge names; may be empty
    let rule: String
    let copyText: String

    /// "192.0.2.20:5432 (postgres)", then the badge when the entry is not
    /// plainly reachable: "· Blocked · <rule>"
    var label: String {
        var label = address
        if !listenerDescription.isEmpty {
            label += " (\(listenerDescription))"
        }
        if let badgeText = NetworkMenuBadgeText.text(badge) {
            label += " · \(badgeText)"
            if badge == SdkNetworkMenuBadgeBlocked && !rule.isEmpty {
                label += " · \(rule)"
            }
        }
        return label
    }
}

/// One device's listeners, as Bridge groups them.
struct NetworkMenuListenerGroupRow: Identifiable, Equatable {
    let id: String
    let deviceName: String
    let thisDevice: Bool
    let badge: String
    /// this desktop's own list waits for the person to confirm it in the app
    let reviewInApp: Bool
    let entries: [NetworkMenuListenerRow]

    /// the device's name, "This device" for this one, with its own badge
    var header: String {
        var header = thisDevice ? String(localized: "This device") : deviceName
        if let badgeText = NetworkMenuBadgeText.text(badge) {
            header += " · \(badgeText)"
        }
        return header
    }
}

/// The listeners section (SdkNetworkMenuListeners...).
enum NetworkMenuListeners: Equatable {
    /// no sidecar listeners here: no section
    case unavailable
    case loading
    /// the person hasn't acknowledged listeners:publish, or the list could
    /// not be read: "Review in app" in the list's place, never an empty list
    case reviewInApp
    case shown(groups: [NetworkMenuListenerGroupRow], overflowCount: Int)
}

/// What the menu shows of the network.
struct NetworkMenuState: Equatable {
    /// a controller is open: someone is signed in
    var active = false
    var thisDevice: NetworkMenuDeviceRow? = nil
    var onlinePeers: [NetworkMenuDeviceRow] = []
    var offlinePeers: [NetworkMenuDeviceRow] = []
    var peerOverflowCount = 0
    var loaded = false
    /// SdkNetworkMenuError...; empty after a success
    var errorId = ""
    var listeners: NetworkMenuListeners = .unavailable
}

/// The words of sidecar's badges. Nil for plainly reachable, and for a badge
/// this build doesn't know.
enum NetworkMenuBadgeText {
    static func text(_ badge: String) -> String? {
        switch badge {
        case SdkNetworkMenuBadgeBlocked:
            return String(localized: "Blocked")
        case SdkNetworkMenuBadgeSharedPort:
            return String(localized: "Shared port")
        case SdkNetworkMenuBadgeNotFromHere:
            return String(localized: "Not from here")
        case SdkNetworkMenuBadgeNoAddress:
            return String(localized: "No address")
        case SdkNetworkMenuBadgeWaiting:
            return String(localized: "Waiting")
        case SdkNetworkMenuBadgeOffline:
            return String(localized: "Offline")
        default:
            return nil
        }
    }
}

/**
 * The sdk's NetworkMenuViewController of the signed-in account, its
 * snapshots mirrored on the main actor.
 *
 * One controller per sign-in, opened on the account api (it needs no device,
 * so the menu works with the tunnel down): NetworkApp follows the device with
 * it, as with the Pro features notice. A new device opens one, and a sign out
 * or another account closes it.
 *
 * The menu's openings come from AppKit's menu tracking: any menu that begins
 * tracking outside the main menu counts, the menu bar extra's among them. A
 * window's context menu counts too, which costs at most the minute's one
 * read. Its calls take no device lock, so they run on the main actor. A
 * listener's hop reads the controller's newest snapshot, so a late delivery
 * never replaces a newer one, and a hop for a closed controller changes
 * nothing.
 */
@MainActor
final class NetworkMenuStore: ObservableObject {

    @Published private(set) var state = NetworkMenuState()

    private var controller: SdkNetworkMenuViewController?
    private var listenerSub: SdkSubProtocol?
    // the device of the sign-in the controller is for, by identity, as in
    // ProFeaturesNoticeStore
    private var device: SdkDeviceRemote?
    // the controller reads ur daemon too
    private var readsDaemon = false
    // each close advances it, so a hop for a closed controller is dropped
    private var generation = 0
    // held for the store's life, the app's
    private var trackingObservers: [NSObjectProtocol] = []
    // a menu outside the main menu is tracking now: AppKit tracks one menu
    // at a time
    private var menuOpen = false

    init() {
        let center = NotificationCenter.default
        trackingObservers = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] notification in
                let menu = notification.object as? NSMenu
                MainActor.assumeIsolated {
                    self?.menuTracking(menu, began: true)
                }
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] notification in
                let menu = notification.object as? NSMenu
                MainActor.assumeIsolated {
                    self?.menuTracking(menu, began: false)
                }
            },
        ]
    }

    /// The signed-in device changed: a device opens a controller on `api`;
    /// none (a sign out) or another one (another account) closes the one
    /// open first. With `readsDaemon`, the sidecar's shell being open, it
    /// reads the network's listeners from ur daemon as well.
    func follow(api: SdkApi?, device: SdkDeviceRemote?, readsDaemon: Bool) {
        guard device !== self.device || device != nil && readsDaemon != self.readsDaemon else {
            return
        }
        close()
        self.device = device
        self.readsDaemon = readsDaemon
        guard let device, let api, let controller = Self.open(api: api, device: device, readsDaemon: readsDaemon) else {
            return
        }
        self.controller = controller
        let generation = self.generation
        listenerSub = controller.add(NetworkMenuChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update(generation: generation)
                }
            }
        })
        if menuOpen {
            controller.menuOpened()
        }
        update(generation: generation)
    }

    private static func open(api: SdkApi, device: SdkDeviceRemote, readsDaemon: Bool) -> SdkNetworkMenuViewController? {
        guard readsDaemon else {
            return api.openNetworkMenuViewController()
        }
        // the sandbox reaches ur only on the socket in this build's container
        let settings = SdkDefaultSidecarSettings()
        settings?.daemonSocketDir = SidecarDaemonSocket.directory
        return api.openNetworkMenuViewController(
            withDaemonSettings: device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState(),
            settings: settings
        )
    }

    /// Copies a row's text, as a click on it asks.
    func copy(_ text: String) {
        guard !text.isEmpty else {
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func menuTracking(_ menu: NSMenu?, began: Bool) {
        // the app's own menu bar and its submenus are not the menu bar extra
        guard let menu, menu.supermenu == nil, menu !== NSApp.mainMenu else {
            return
        }
        menuOpen = began
        if began {
            controller?.menuOpened()
        } else {
            controller?.menuClosed()
        }
    }

    /// Drops the listener, then closes the controller.
    private func close() {
        generation += 1
        listenerSub?.close()
        listenerSub = nil
        controller?.close()
        controller = nil
        if state != NetworkMenuState() {
            state = NetworkMenuState()
        }
    }

    private func update(generation: Int) {
        guard generation == self.generation, let controller, let snapshot = controller.getSnapshot() else {
            return
        }
        let next = Self.state(of: snapshot)
        if next != state {
            state = next
        }
    }

    /// The snapshot in the plain values the menu draws.
    static func state(of snapshot: SdkNetworkMenuSnapshot) -> NetworkMenuState {
        func row(_ device: SdkNetworkMenuDevice) -> NetworkMenuDeviceRow {
            NetworkMenuDeviceRow(
                id: device.clientId?.idStr ?? device.copyText,
                name: device.name,
                platform: device.platform,
                online: device.online,
                copyText: device.copyText
            )
        }
        var state = NetworkMenuState()
        state.active = true
        if let thisDevice = snapshot.thisDevice {
            state.thisDevice = row(thisDevice)
        }
        if let peers = snapshot.peers {
            for i in 0..<peers.len() {
                guard let peer = peers.get(i) else {
                    continue
                }
                if peer.online {
                    state.onlinePeers.append(row(peer))
                } else {
                    state.offlinePeers.append(row(peer))
                }
            }
        }
        state.peerOverflowCount = snapshot.peerOverflowCount
        state.loaded = snapshot.loaded
        state.errorId = snapshot.errorId
        switch snapshot.listenersState {
        case SdkNetworkMenuListenersLoading:
            state.listeners = .loading
        case SdkNetworkMenuListenersReviewInApp, SdkNetworkMenuListenersFailed:
            state.listeners = .reviewInApp
        case SdkNetworkMenuListenersShown:
            var groups: [NetworkMenuListenerGroupRow] = []
            if let listenerGroups = snapshot.listenerGroups {
                for i in 0..<listenerGroups.len() {
                    guard let group = listenerGroups.get(i) else {
                        continue
                    }
                    var entries: [NetworkMenuListenerRow] = []
                    if let groupEntries = group.entries {
                        for j in 0..<groupEntries.len() {
                            guard let entry = groupEntries.get(j) else {
                                continue
                            }
                            entries.append(NetworkMenuListenerRow(
                                id: "\(group.sidecarId)/\(entry.kind)/\(entry.proto)/\(entry.address)",
                                address: entry.address,
                                listenerDescription: entry.listenerDescription,
                                badge: entry.badge,
                                rule: entry.rule,
                                copyText: entry.copyText
                            ))
                        }
                    }
                    groups.append(NetworkMenuListenerGroupRow(
                        id: group.sidecarId,
                        deviceName: group.deviceName,
                        thisDevice: group.thisDevice,
                        badge: group.badge,
                        reviewInApp: group.reviewInApp,
                        entries: entries
                    ))
                }
            }
            state.listeners = .shown(groups: groups, overflowCount: snapshot.listenerOverflowCount)
        default:
            state.listeners = .unavailable
        }
        return state
    }
}

/// The controller's listener, calling a closure on an sdk thread.
private final class NetworkMenuChangeListener: NSObject, SdkNetworkMenuChangeListenerProtocol {
    private let callback: @Sendable () -> Void

    init(_ callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func networkMenuChanged(_ snapshot: SdkNetworkMenuSnapshot?) {
        callback()
    }
}

/**
 * The menu bar extra's network rows: this device, the Devices submenu and the
 * Listeners submenu (sidecar DESIGN-UI.md D1 to D3). Signed out, none. Each
 * row's click copies its text; "Review in app" opens the window.
 */
struct NetworkMenuSection: View {
    let state: NetworkMenuState
    let copy: (String) -> Void
    let openApp: () -> Void

    var body: some View {
        if state.active {
            Divider()

            if let thisDevice = state.thisDevice {
                Text("This device")
                Button(thisDevice.label) {
                    copy(thisDevice.copyText)
                }
            }

            Menu(String(localized: "Devices")) {
                devices
            }

            listeners
        }
    }

    @ViewBuilder
    private var devices: some View {
        if !state.loaded {
            if state.errorId == SdkNetworkMenuErrorSignInRequired {
                Text("Sign in again to manage devices.")
            } else if !state.errorId.isEmpty {
                Text("Couldn't load your devices.")
            } else {
                Text("Loading...")
            }
        } else if state.onlinePeers.isEmpty && state.offlinePeers.isEmpty {
            Text("None")
        } else {
            ForEach(state.onlinePeers) { peer in
                Button(peer.label) {
                    copy(peer.copyText)
                }
            }
            if !state.offlinePeers.isEmpty {
                Divider()
                Text("Offline")
                ForEach(state.offlinePeers) { peer in
                    Button(peer.label) {
                        copy(peer.copyText)
                    }
                }
            }
            if 0 < state.peerOverflowCount {
                Divider()
                Text("\(state.peerOverflowCount) more")
            }
        }
    }

    @ViewBuilder
    private var listeners: some View {
        switch state.listeners {
        case .unavailable:
            EmptyView()
        case .loading:
            Menu(String(localized: "Listeners")) {
                Text("Loading...")
            }
        case .reviewInApp:
            Menu(String(localized: "Listeners")) {
                Button(String(localized: "Review in app")) {
                    openApp()
                }
            }
        case .shown(let groups, let overflowCount):
            Menu(String(localized: "Listeners")) {
                if groups.isEmpty {
                    Text("None")
                }
                ForEach(groups) { group in
                    Text(group.header)
                    if group.reviewInApp {
                        Button(String(localized: "Review in app")) {
                            openApp()
                        }
                    }
                    ForEach(group.entries) { entry in
                        Button(entry.label) {
                            copy(entry.copyText)
                        }
                    }
                    Divider()
                }
                if 0 < overflowCount {
                    Text("\(overflowCount) more")
                }
            }
        }
    }
}
#endif
