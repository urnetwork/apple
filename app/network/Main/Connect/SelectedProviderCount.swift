//
//  SelectedProviderCount.swift
//  URnetwork
//

import Foundation

/// The provider count to show for the selected location on the connect screen.
///
/// The selected location is a copy taken when it was chosen, so its count is
/// as old as the selection. Whenever the provider list has been fetched since,
/// its entry for the same location id has the current count, so that one is
/// shown; the selection's own count is the fallback.
///
/// `fetched` holds the fetched locations' provider counts by location id
/// (ProviderListStore.providerCounts).
func selectedProviderCount(
    selectedId: String?,
    selectedCount: Int,
    fetched: [String: Int]
) -> Int {
    guard let selectedId else {
        return selectedCount
    }
    return fetched[selectedId] ?? selectedCount
}
