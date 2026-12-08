//
//  ProviderLocationsStore.swift
//  URnetwork
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * One currently connected provider, as rendered by the globe and the list.
 * The rows arrive in the SDK view controller's display order — west to east
 * about the providers' centroid, then the ones with no coordinates — so the
 * list reads left to right in the order the globe's wheel steps through.
 */
struct ProviderLocationRow: Identifiable, Equatable {

    let clientId: SdkId
    let country: String
    let countryCode: String
    let region: String
    let city: String
    // false when the provider's location is unknown: the user's own fixed
    // peers, restored window identities, and older servers
    let hasLocation: Bool
    // the coordinates to plot: the city centroid when known, else the region
    // centroid. nil when the provider has no coordinates at all
    let lat: Double?
    let lon: Double?
    // unix millis; the UI ticks the duration locally against this
    let connectedSinceMillis: Int64
    // the provider's address-family label as the SDK spells it: "both", "v4"
    // or "v6" (connect/IPV6.md D2). Legacy providers read as "v4"
    let ipFamilyLabel: String
    // the extenders carrying this client's connection to the provider right
    // now (connect/EXTENDER.md K1), in the SDK's order, which is the order of
    // the dot's rings from the outside in: none over a direct or p2p route, one
    // through an extender, briefly two across a transport migration
    let extenders: [ProviderExtender]

    var id: String {
        clientId.idStr
    }

    var plottable: Bool {
        lat != nil && lon != nil
    }

    // compare by the stable string id — SdkId is an SDK object compared by
    // identity, which differs on every re-read and would defeat the dedup
    static func == (lhs: ProviderLocationRow, rhs: ProviderLocationRow) -> Bool {
        lhs.id == rhs.id
            && lhs.country == rhs.country
            && lhs.countryCode == rhs.countryCode
            && lhs.region == rhs.region
            && lhs.city == rhs.city
            && lhs.hasLocation == rhs.hasLocation
            && lhs.lat == rhs.lat
            && lhs.lon == rhs.lon
            && lhs.connectedSinceMillis == rhs.connectedSinceMillis
            && lhs.ipFamilyLabel == rhs.ipFamilyLabel
            && lhs.extenders == rhs.extenders
    }
}

/// One extender on a provider's route: its address and its color (K3), paired
/// by the SDK. The address is the extender's id on the provider rows (K9).
struct ProviderExtender: Identifiable, Equatable {

    let ip: String
    let colorHex: String

    var id: String {
        ip
    }
}

/// Pairs the SDK's comma-separated extender addresses and colors by index (K1,
/// K3). The SDK keeps the two lists the same length; if they ever differ, the
/// unpaired tail is dropped rather than drawn in a made-up color.
func providerExtenders(ips: String, colorHexes: String) -> [ProviderExtender] {
    zip(
        extenderCommaSeparatedValues(ips),
        extenderCommaSeparatedValues(colorHexes)
    ).map { ProviderExtender(ip: $0, colorHex: $1) }
}

private class ConnectedProviderLocationsListener: NSObject, SdkConnectedProviderLocationChangeListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func connectedProviderLocationsChanged() {
        callback()
    }
}

private class ProviderLocationsRemoteListener: NSObject, SdkRemoteChangeListenerProtocol {
    private let callback: (Bool) -> Void
    init(callback: @escaping (Bool) -> Void) {
        self.callback = callback
    }
    func remoteChanged(_ remoteConnected: Bool) {
        callback(remoteConnected)
    }
}

private class SelectedProviderLocationListener: NSObject, SdkSelectedProviderLocationChangeListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func selectedProviderLocationChanged() {
        callback()
    }
}

/**
 * Publishes the currently connected providers and their locations.
 *
 * The SDK change listener carries no payload — it is a signal that the window
 * changed, so every notify re-reads the view controller's
 * `getProviderLocations()`. That is the same window the device reports, in the
 * shared display order, and it is read from the controller rather than the
 * device so the rows and the selection always come from one snapshot.
 *
 * The SDK hands back fresh proxy objects on every read, so the rows are
 * compared by value and only published when something actually changed: the
 * view also runs a one-second duration clock, and republishing an identical
 * list under it would rebuild the globe once a second.
 */
@MainActor
class ProviderLocationsStore: ObservableObject {

    @Published private(set) var rows: [ProviderLocationRow] = []

    /// the row the globe is centered on; kept in sync with the list selection
    @Published var selectedClientId: String? = nil

    // Whether the window state is live. It lives in the network extension's
    // device, and the extension only runs while the tunnel is up: with the RPC
    // down there is nothing real to report, and rendering the empty store as
    // "no providers connected" presents a stale zero as fact. The view shows
    // the disabled-discovery treatment instead while this is false.
    @Published private(set) var providersAvailable: Bool = false

    // Whether the extension's device keeps a stay's extender pin (EXTENDER.md
    // K10), which an older build would drop. The sdk reads it for the stay
    // decision; this follows it, read again on every reconnect since the
    // extension can be a different build by then, so the rows draw again.
    @Published private(set) var supportsExtenderPin: Bool = false

    private var device: SdkDeviceRemote?
    private var locationsSub: SdkSubProtocol?
    private var remoteSub: SdkSubProtocol?
    // the selection and the globe's scroll wheel live in the SDK's shared
    // ProviderLocationsViewController, so every platform steps identically
    private var viewController: SdkProviderLocationsViewController?
    private var selectedSub: SdkSubProtocol?

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        let vc = device.openProviderLocationsViewController()
        self.viewController = vc
        self.selectedSub = vc?.add(SelectedProviderLocationListener { [weak self] in
            DispatchQueue.main.async {
                self?.updateSelection()
            }
        })
        self.locationsSub = device.add(ConnectedProviderLocationsListener { [weak self] in
            DispatchQueue.main.async {
                self?.update()
            }
        })
        self.remoteSub = device.add(ProviderLocationsRemoteListener { [weak self] remoteConnected in
            DispatchQueue.main.async {
                self?.providersAvailable = remoteConnected
                if remoteConnected {
                    // the reconnect listener-sync pushes fresh window events;
                    // refresh defensively so a just-enabled view never shows a
                    // stale empty list
                    self?.update()
                    self?.updateSupportsExtenderPin()
                }
            }
        })
        // GetRemoteConnected — swift's importer strips the redundant "Remote"
        self.providersAvailable = device.getConnected()
        update()
        updateSupportsExtenderPin()
    }

    func reset() {
        locationsSub?.close()
        locationsSub = nil
        remoteSub?.close()
        remoteSub = nil
        selectedSub?.close()
        selectedSub = nil
        if let viewController {
            // the manager owns the controller, so close it through the device
            // that opened it — closing it directly leaks the ownership entry
            if let device {
                device.close(viewController)
            } else {
                viewController.close()
            }
        }
        viewController = nil
        device = nil
        rows = []
        selectedClientId = nil
        providersAvailable = false
        supportsExtenderPin = false
    }

    func select(_ clientId: String?) {
        viewController?.setSelectedClientId(clientId ?? "")
    }

    /// What the provider's row shows for "Stay on this exit", the sdk's: the
    /// selected row offers it, through the row's extender when the device
    /// keeps a pin, and the provider the connection stays on says so.
    func stayOnExit(_ clientId: String) -> SdkStayOnExit? {
        viewController?.getStayOnExit(clientId)
    }

    /// The location "Stay on this exit" connects to for the provider's row,
    /// the sdk's: the provider alone, by client id, as a public exit, through
    /// the extender the stay pins. Nil when the connection already stays on it.
    func stayOnExitLocation(_ clientId: String) -> SdkConnectLocation? {
        viewController?.getStayOnExitLocation(clientId)
    }

    /// The extender the current location's stay pins, "" for none.
    var stayingExtenderIp: String {
        viewController?.getStayingExtenderIp() ?? ""
    }

    /**
     * Moves the globe's wheel selection by `steps` providers, positive east.
     * The order (west to east relative to the providers' centroid) and the
     * clamping at the wheel's ends live in the SDK view controller, shared by
     * every platform.
     */
    func step(_ steps: Int) {
        viewController?.stepSelection(Int32(clamping: steps))
    }

    private func updateSupportsExtenderPin() {
        let supports = device?.getSupportsExtenderPin() ?? false
        if supportsExtenderPin != supports {
            supportsExtenderPin = supports
        }
    }

    // The view controller keeps the selection pointed at a connected provider —
    // the longest connected one by default, the nearest one when the selected
    // provider leaves — so this only mirrors its state ("" = no providers at
    // all).
    private func updateSelection() {
        let selected = viewController?.getSelectedClientId() ?? ""
        let next = selected.isEmpty ? nil : selected
        if selectedClientId != next {
            selectedClientId = next
        }
    }

    /**
     * Drops the provider from the connection and stops it being re-discovered
     * for the rest of this connection. The row goes when the SDK tells its
     * listeners, at once: a removed provider stays out of the connected
     * provider locations until the window reports it gone (support inbox
     * 10222), so the list is not trimmed here first.
     *
     * The view controller moves the selection to the nearest provider when the
     * removed one was selected, so there is nothing to clear here.
     */
    func removeProvider(_ row: ProviderLocationRow) {
        viewController?.removeProvider(row.id)
    }

    private func update() {
        var newRows: [ProviderLocationRow] = []
        if let list = viewController?.getProviderLocations() {
            for i in 0..<list.len() {
                guard let location = list.get(i), let clientId = location.clientId else {
                    continue
                }
                let lat: Double?
                let lon: Double?
                if location.hasCityCoordinates {
                    lat = location.cityLat
                    lon = location.cityLon
                } else if location.hasRegionCoordinates {
                    lat = location.regionLat
                    lon = location.regionLon
                } else {
                    lat = nil
                    lon = nil
                }
                newRows.append(
                    ProviderLocationRow(
                        clientId: clientId,
                        country: location.country,
                        countryCode: location.countryCode,
                        region: location.region,
                        city: location.city,
                        hasLocation: location.hasLocation,
                        lat: lat,
                        lon: lon,
                        connectedSinceMillis: location.connectedSinceMillis,
                        ipFamilyLabel: location.ipFamilyLabel,
                        extenders: providerExtenders(
                            ips: location.extenderIps,
                            colorHexes: location.extenderColorHexes
                        )
                    )
                )
            }
        }

        // only publish when the values actually changed
        if newRows != rows {
            withAnimation(.easeInOut(duration: 0.25)) {
                rows = newRows
            }
        }
        // the view controller drops a selection whose provider left the window
        updateSelection()
    }
}
