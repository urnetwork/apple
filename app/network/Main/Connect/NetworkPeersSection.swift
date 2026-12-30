//
//  NetworkPeersSection.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/8/26.
//

import SwiftUI
import URnetworkSdk

/**
 * Network peers pinned at the top of the available providers list.
 * Shows the connected peers with provide enabled, updating in real time.
 * Hidden while there are no peers. A network with too many devices to list
 * says so in their place, and opens the devices page.
 */
struct NetworkPeersSection: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var networkPeersStore: NetworkPeersStore

    let selectedProvider: SdkConnectLocation?
    let connect: (SdkConnectLocation) -> Void

    #if os(iOS)
    let padding: CGFloat = 16
    #elseif os(macOS)
    let padding: CGFloat = 0
    #endif

    var body: some View {

        if networkPeersStore.isListOff {

            Section(header: header) {
                NetworkPeersListOff()
                    .padding(.horizontal, padding)
                    .padding(.vertical, KitSpace.s)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

        } else if !networkPeersStore.connectedProvidePeers.isEmpty {

            Section(header: header) {

                ForEach(networkPeersStore.connectedProvidePeers) { peer in
                    NetworkPeerRow(
                        peer: peer,
                        isSelected: isSelected(peer),
                        connect: {
                            connect(peer.toConnectLocation())
                        }
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                }

            }

        }
    }

    private var header: some View {
        HStack {
            Text("Network peers")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            Spacer()
        }
        .padding(.horizontal, padding)
        .padding(.vertical, KitSpace.s)
    }

    private func isSelected(_ peer: NetworkPeerItem) -> Bool {
        guard let selectedClientId = selectedProvider?.connectLocationId?.clientId else {
            return false
        }
        return selectedClientId.idStr == peer.clientId.idStr
    }
}

/// In the place of the network's other devices, where the platform doesn't list
/// them live: never a count, which would be a zero that nobody counted.
struct NetworkPeersListOff: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager

    var fillsWidth: Bool = true

    @State private var isManagingDevices = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KitSpace.m) {
            Text("Your network has too many devices to show here.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)

            if fillsWidth {
                Spacer(minLength: 0)
            }

            Button("Manage devices") {
                isManagingDevices = true
            }
            .font(themeManager.currentTheme.secondaryBodyFont)
            .accessibilityIdentifier("acceptance.peers.manageDevices")
        }
        .sheetOffTheFold(isPresented: $isManagingDevices) {
            if let device = deviceManager.device {
                ManageDevicesSheet(
                    store: ManageDevicesStore.forDevice(device),
                    dismiss: { isManagingDevices = false }
                )
                .environmentObject(ThemeManager.sheet)
            }
        }
    }
}

struct NetworkPeerRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    let peer: NetworkPeerItem
    let isSelected: Bool
    let connect: () -> Void

    #if os(iOS)
    let padding: CGFloat = 16
    #elseif os(macOS)
    let padding: CGFloat = 0
    #endif

    var body: some View {
        HStack {

            ProviderColorCircle(
                color: Color(hex: SdkGetColorHex(peer.clientId.idStr))
            )

            Spacer().frame(width: KitSpace.l)

            VStack(alignment: .leading) {

                Text(peer.displayName)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)

                if !peer.deviceName.isEmpty && !peer.deviceSpec.isEmpty {
                    Text(peer.deviceSpec)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }

            }

            Spacer()

            HStack {

                /**
                 * providing
                 */
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(.urGreen)

                Spacer().frame(width: KitSpace.l)

                Image(systemName: "checkmark")
                    .foregroundColor(isSelected ? ThemePalette.accentMarkColor : .clear)
                    .font(.system(size: 20))

            }

        }
        .padding(.vertical, KitSpace.s)
        .padding(.horizontal, padding)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            connect()
        }
        .accessibilityIdentifier(peer.acceptanceIdentifier)
        .listRowBackground(Color.clear)
    }
}
