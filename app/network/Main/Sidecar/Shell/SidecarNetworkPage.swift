//
//  SidecarNetworkPage.swift
//  URnetwork
//
//  Account › Network, while the sidecar's tabs show: the list of locations and
//  providers that Connect opens, as a page. A choice connects there and shows
//  the Connect tab, where the connection is.
//

import SwiftUI

struct SidecarNetworkPage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var connectViewModel: ConnectViewModel
    @State private var isRefreshing = false

    @ObservedObject var providerListStore: ProviderListStore
    let openConnect: () -> Void

    var body: some View {
        ProviderListSheetView(
            selectedProvider: connectViewModel.selectedProvider,
            connect: { provider in
                connectViewModel.connect(provider)
                openConnect()
            },
            connectBestAvailable: {
                connectViewModel.connectBestAvailable()
                openConnect()
            },
            isLoading: providerListStore.showLoadingPlaceholder,
            isRefreshing: isRefreshing,
            providerCountries: providerListStore.providerCountries,
            providerDevices: providerListStore.providerDevices,
            providerRegions: providerListStore.providerRegions,
            providerCities: providerListStore.providerCities,
            providerBestSearchMatches: providerListStore.providerBestSearchMatches,
            favoriteLocations: connectViewModel.favoriteLocations,
            feedNotice: providerListStore.feedNotice,
            retry: {
                Task { await filter() }
            }
        )
        .searchable(text: $providerListStore.searchQuery, prompt: "Search providers")
        .refreshable {
            isRefreshing = true
            await filter()
            isRefreshing = false
        }
        .task {
            await providerListStore.loadForPresentation {
                connectViewModel.updateContractStatus()
            }
        }
        .navigationTitle("Network")
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }

    private func filter() async {
        _ = await providerListStore.filterLocations(providerListStore.searchQuery)
    }
}
