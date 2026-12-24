//
//  NetworkMenuStore.swift
//  URnetwork
//
//  The network in the menu bar extra's menu (owner, 2026-12-01: "can the
//  desktop menu bar apps show the peer clients and active listeners on the
//  network in the menu, similar to the tailscale menu bar apps?"): this
//  device, the network's other devices and whether each is online, the
//  network's listeners, the person's programs and what is left open (sidecar
//  DESIGN-UI.md D1 to D4).
//
//  The sdk decides all of it (network_menu_view_controller.go): what is
//  listed, in what order, what a row copies or opens, and when anything is
//  read. It reads the devices when the menu opens, at most once a minute, and
//  every minute while the menu stays open, never while it is closed. The
//  listeners, the programs and what is left open are sidecar's, which the sdk
//  reads from the app's own Sidecar while one is open for the sign-in
//  (SidecarHost); until then the menu has none of them. This store mirrors the
//  controller's rows on the main actor in plain values (NetworkMenuRows.swift),
//  and tells it when the menu opens and closes. A row's click copies its text
//  or opens its page; the menu changes nothing.
//
//  macOS only: the menu bar extra is the menu.
//

#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import URnetworkSdk

/// What the menu shows of the network.
struct NetworkMenuState: Equatable {
    /// a controller is open: someone is signed in
    var active = false
    /// of every section, in the sdk's order
    var rows: [NetworkMenuRow] = []

    /// None for a section that isn't shown.
    func rows(_ sectionId: String) -> [NetworkMenuRow] {
        rows.filter { $0.sectionId == sectionId }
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
    // the Sidecar the controller reads too, by the host's id for it
    private var sidecarId: Int64?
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
    /// open first. With `ready`, the open Sidecar of this device's sign-in,
    /// it reads the network's listeners from it as well.
    func follow(api: SdkApi?, device: SdkDeviceRemote?, ready: SidecarHost.Ready?) {
        let ready = ready?.account.device === device ? ready : nil
        guard device !== self.device || device != nil && ready?.id != sidecarId else {
            return
        }
        close()
        self.device = device
        sidecarId = ready?.id
        guard device != nil, let api, let controller = Self.open(api: api, sidecar: ready?.sidecar) else {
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

    private static func open(api: SdkApi, sidecar: SdkSidecar?) -> SdkNetworkMenuViewController? {
        sidecar.map { api.openNetworkMenuViewController(withSidecar: $0) } ?? api.openNetworkMenuViewController()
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
        NetworkMenuState(
            active: true,
            rows: (0..<(snapshot.rows?.len() ?? 0)).compactMap { snapshot.rows?.get($0).flatMap(NetworkMenuRow.init) }
        )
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
 * The menu bar extra's network rows (sidecar DESIGN-UI.md D1 to D4): how the
 * storage stands and this device, the submenus of devices, listeners and
 * programs, and what is left open. Signed out, none.
 *
 * A click acts on the row as it was drawn. The sdk could be asked for the row
 * once more (getRow), but it forgets the sections of an opening when the menu
 * closes, and AppKit closes a menu before it sends the click.
 */
struct NetworkMenuSection: View {
    let state: NetworkMenuState
    let copy: (String) -> Void
    let open: (SidecarPlace) -> Void

    var body: some View {
        if state.active {
            Divider()
            rows(SdkNetworkMenuSectionTop)
            submenu(String(localized: "Devices"), SdkNetworkMenuSectionDevices)
            submenu(String(localized: "Listeners"), SdkNetworkMenuSectionListeners)
            submenu(sidecarText("bot_programs_title"), SdkNetworkMenuSectionPrograms)
            rows(SdkNetworkMenuSectionLeftOpen)
        }
    }

    @ViewBuilder
    private func submenu(_ title: String, _ sectionId: String) -> some View {
        if !state.rows(sectionId).isEmpty {
            Menu(title) {
                rows(sectionId)
            }
        }
    }

    private func rows(_ sectionId: String) -> some View {
        ForEach(state.rows(sectionId)) { row in
            switch row.kind {
            case .label:
                Text(verbatim: row.label)
            case .copy(let text):
                Button { copy(text) } label: { Text(verbatim: row.label) }
            case .open(let place):
                Button { open(place) } label: { Text(verbatim: row.label) }
            case .separator:
                Divider()
            }
        }
    }
}
#endif
