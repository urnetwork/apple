//
//  ApiEgress.swift
//  URnetwork
//
//  The app's own API calls never go through its tunnel (SPEC P20, owner
//  2026-12-15; connect CODESTYLE.md "API and connect calls bypass the
//  tunnel"): reading the plan and the balance, redeeming a code and issuing an
//  offer work in every tunnel state, at the data limit and with the kill
//  switch armed included.
//
//  How, on every Apple target (iOS, the Mac App Store app and the direct
//  download): while this app's own tunnel is up (connecting, connected, held
//  at the data limit, or kept up by the kill switch), the sdk's sockets in
//  this process are bound to the physical interface
//  (SdkSetEgressInterfaceIndex, connect egress_darwin.go: IP_BOUND_IF /
//  IPV6_BOUND_IF). While URnetwork's VPN is off nothing is bound, so the
//  app's calls never step around another VPN the user runs (parity decision
//  2026-12-15; Windows permits itself only while connected or armed, Android
//  excludes itself only from its own VPN). The status is this app's own
//  profiles' (TunnelStatusObserver), never another VPN's. The packet tunnel installs default routes but
//  never sets includeAllNetworks or enforceRoutes, so a socket bound to the
//  physical interface keeps that interface's scoped route and leaves outside
//  the tunnel; the split tunnel's relays rely on the same rule
//  (SplitTunnelProxyProvider.swift). The rule that connected traffic is held
//  until a provider answers (owner 2026-12-16) keeps it so: a tunnel that holds
//  the traffic is recovered in place, not with either setting
//  (vpnTunnelHoldsTraffic). Names resolve outside the tunnel too:
//  the sdk resolves the network space's domains (api.bringyour.com and the
//  rest of bringyour.com) through its own DoH (InternalDohDomains), whose
//  sockets are bound the same way, and dials the answer by address.
//
//  What is bound is only what the sdk dials through connect in this process:
//  the API and its DoH, extender and seed paths, log uploads, and on macOS the
//  app's own provider while the VPN is off (AppProviderHost), whose traffic
//  never belongs in this device's tunnel either. Everything else keeps the
//  tunnel and the kill switch: other apps, the browser (a ur.io page
//  included, SPEC D3 addendum), this app's URLSession traffic, and the sdk's
//  chain rpc clients, which use Go's default transport. The device rpc to the
//  tunnel is loopback and dials without connect's dialer.
//
//  A whole-app exclusion is not available here: neither iOS nor macOS lets a
//  packet tunnel leave out the app that owns it (per-app VPN rules need a
//  managed device), and the macOS split tunnel (macOS 15, opt-in, running
//  only while a connection is wanted) relays an excluded app's flows by this
//  same binding. The tunnel's own connect and API connections are the
//  provider process's own sockets, which the system never routes into the
//  provider's tunnel, in every state.
//

import Foundation
import Network
import URnetworkSdk

/// A network interface as the path monitor lists it: its kind and index.
struct ApiEgressCandidate: Equatable {
    var type: NWInterface.InterfaceType
    var index: Int
}

/**
 * The interface the sdk's sockets bind to: the first physical interface
 * (Wi-Fi, wired, cellular) in the path's order of preference, or 0 (unbound,
 * the routing table decides) when there is none. Never the packet tunnel's
 * own interface (`.other`, a utun) and never loopback.
 */
func apiEgressInterfaceIndex(_ candidates: [ApiEgressCandidate]) -> Int {
    candidates.first { candidate in
        0 < candidate.index && apiEgressPhysicalTypes.contains(candidate.type)
    }?.index ?? 0
}

/// The interface kinds that leave the device directly.
let apiEgressPhysicalTypes: [NWInterface.InterfaceType] = [.wifi, .wiredEthernet, .cellular]

/**
 * Whether this app's own tunnel is up, from its profiles' status
 * (TunnelStatusObserver.tunnelStatus): connecting, connected (held at the
 * data limit and kept up by the kill switch included), reasserting, and
 * disconnecting while its routes may still be in place. Off: disconnected,
 * or no profile. Nil when the status could not be read (a failed profile
 * load): what was known stays.
 */
func apiEgressTunnelUp(_ tunnelStatus: String) -> Bool? {
    switch tunnelStatus {
    case SdkAppProviderTunnelStatusConnecting,
         SdkAppProviderTunnelStatusConnected,
         SdkAppProviderTunnelStatusReasserting,
         SdkAppProviderTunnelStatusDisconnecting:
        return true
    case SdkAppProviderTunnelStatusDisconnected,
         SdkAppProviderTunnelStatusInvalid:
        return false
    default:
        return nil
    }
}

/**
 * Keeps the sdk's egress interface on the physical interface while this app's
 * own tunnel is up, and unbound while it is off, as the network and the
 * tunnel change, from launch (NetworkApp) for the life of the process. A
 * change of the bound index also tells the sdk (SdkNetworkChanged), so the
 * API's pooled connections dial again, bound or not, instead of waiting out
 * the old path.
 *
 * Its state is read and written on `queue` only, and the tunnel observer on
 * the main actor only, hence the unchecked Sendable.
 */
final class ApiEgressBinding: @unchecked Sendable {

    static let shared = ApiEgressBinding()

    private let queue = DispatchQueue(label: "network.ur.api-egress")
    private let bind: (Int) -> Void
    private var monitor: NWPathMonitor?
    @MainActor private var tunnelStatusObserver: TunnelStatusObserver?
    /// the physical interface the path lists first; 0 when none
    private var physicalIndex = 0
    /// whether this app's own tunnel is up; off until its status is read
    private var tunnelUp = false
    /// the index last handed to `bind`; 0 before any
    private(set) var boundIndex = 0

    /// `bind` hands an index to the sdk; a test records it instead.
    init(bind: @escaping (Int) -> Void = ApiEgressBinding.sdkBind) {
        self.bind = bind
    }

    /// The same interface for both families: an index names the interface,
    /// whatever the address family.
    static func sdkBind(_ index: Int) {
        SdkSetEgressInterfaceIndex(index, index)
        SdkNetworkChanged()
    }

    /// Starts following the network and this app's tunnel. Once per process.
    @MainActor
    func start() {
        if tunnelStatusObserver == nil {
            let observer = TunnelStatusObserver()
            tunnelStatusObserver = observer
            observer.start(onStatus: { [weak self] status in
                self?.queue.async {
                    self?.tunnelStatusChanged(status)
                }
            }, onConnect: { _ in })
        }
        queue.async { [weak self] in
            guard let binding = self, binding.monitor == nil else {
                return
            }
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                self?.pathUpdated(path.availableInterfaces.map {
                    ApiEgressCandidate(type: $0.type, index: $0.index)
                })
            }
            binding.monitor = monitor
            monitor.start(queue: binding.queue)
        }
    }

    /// A path update: the physical interface it lists first. On the queue (a
    /// test calls it directly).
    func pathUpdated(_ candidates: [ApiEgressCandidate]) {
        physicalIndex = apiEgressInterfaceIndex(candidates)
        apply()
    }

    /// This app's tunnel status (SdkAppProviderTunnelStatus...). On the queue
    /// (a test calls it directly).
    func tunnelStatusChanged(_ status: String) {
        guard let up = apiEgressTunnelUp(status) else {
            return
        }
        tunnelUp = up
        apply()
    }

    /// Binds the physical interface while the tunnel is up, nothing while it
    /// is off, when that changed.
    private func apply() {
        let index = tunnelUp ? physicalIndex : 0
        guard index != boundIndex else {
            return
        }
        boundIndex = index
        bind(index)
    }
}
