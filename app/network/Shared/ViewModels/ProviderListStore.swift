//
//  ProviderListStore.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/04/15.
//

import Foundation
import URnetworkSdk
import Combine

/**
 * The location list, drawn from the sdk's LocationsViewController. It opens on
 * the api (UrApiService.openLocationsViewController), since the list needs no
 * device, and this app's device lives in the network extension: nothing here
 * waits on the extension or its RPC lock. The controller trims the query,
 * orders and fences the requests, keeps the last rows through a failed
 * request, and, while the profile the app connects with has post-quantum
 * encryption on, lists only the locations with post-quantum supply
 * (setPostQuantumEncryption), as the other apps do.
 */
@MainActor
public final class ProviderListStore: ObservableObject {
    
    /**
     * Provider groups
     */
    @Published private(set) var providerCountries: [SdkConnectLocation] = []
    @Published private(set) var providerDevices: [SdkConnectLocation] = []
    @Published private(set) var providerRegions: [SdkConnectLocation] = []
    @Published private(set) var providerCities: [SdkConnectLocation] = []
    @Published private(set) var providerBestSearchMatches: [SdkConnectLocation] = []

    // Each fetched location's provider count, by its id. Every field of an sdk
    // location is a call into the sdk, so these are read once as the locations
    // come, not each time a screen draws a count.
    @Published private(set) var providerCounts: [String: Int] = [:]
    
    /**
     * Provider loading state
     */
    @Published private(set) var providersLoading: Bool = false

    // What the list says over its rows, as the sdk decides it
    // (LocationsSnapshot.FeedNotice): loading, failed, no results or none.
    // The rows are the snapshot's too: a same-query refresh keeps them, a new
    // query's rows replace them once they come, and a failed new query shows
    // none, since the last rows answer another query.
    @Published private(set) var feedNotice: String = SdkLocationsFeedNoticeNone

    // the notice says loading and no rows show yet
    var showLoadingPlaceholder: Bool {
        feedNotice == SdkLocationsFeedNoticeLoading && providerCountries.isEmpty
            && providerDevices.isEmpty && providerRegions.isEmpty && providerCities.isEmpty
            && providerBestSearchMatches.isEmpty
    }
    
    /**
     * Search
     */
    private var cancellables = Set<AnyCancellable>()
    @Published var searchQuery: String = ""
    // the query the rows answer
    private var lastQuery: String?
    // the query the controller was last asked
    private var requestedQuery: String?
    // the callers waiting on the latest request
    private var waiters: [CheckedContinuation<Result<Void, Error>, Never>] = []
    
    private var currentSearchTask: Task<Void, Never>?
    
    private var urApiService: UrApiServiceProtocol
    private var viewController: SdkLocationsViewController?
    private var locationsSub: SdkSubProtocol?
    // whether the profile the app connects with has post-quantum encryption
    // on. A store that searches every location (an exclusion) leaves it off.
    private var postQuantumEncryption = false

    // while the home screen shows, fetch the locations again so the selected
    // location's provider count follows the network
    private let refreshSchedule: RefreshTimerScheduler
    private lazy var refreshTicker = LocationsRefreshTicker(
        schedule: refreshSchedule,
        isFetching: { [unowned self] in self.providersLoading },
        refresh: { [unowned self] in
            Task { _ = await self.filterLocations(self.searchQuery) }
        }
    )
    
    init(
        urApiService: UrApiServiceProtocol,
        postQuantumEncryption: Bool = false,
        refreshSchedule: @escaping RefreshTimerScheduler = scheduleFoundationRefreshTimer
    ) {
        self.urApiService = urApiService
        self.postQuantumEncryption = postQuantumEncryption
        self.refreshSchedule = refreshSchedule
        
        $searchQuery
            // Each visible picker owns its first fetch. @Published's initial
            // empty value otherwise races the sheet's onAppear request.
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] query in
                self?.performSearch(query)
            }
            .store(in: &cancellables)
        
    }

    deinit {
        locationsSub?.close()
        viewController?.close()
    }

    /**
     * The post-quantum setting of the profile the app connects with. While it
     * is on the controller lists only the locations with post-quantum supply,
     * and a change asks again with the current query.
     */
    func setPostQuantumEncryption(_ postQuantumEncryption: Bool) {
        self.postQuantumEncryption = postQuantumEncryption
        viewController?.setPostQuantumEncryption(postQuantumEncryption)
    }

    private func openViewController() -> SdkLocationsViewController? {
        if let viewController {
            return viewController
        }
        guard let viewController = urApiService.openLocationsViewController() else {
            return nil
        }
        // before the first request, so it lists under the setting
        viewController.setPostQuantumEncryption(postQuantumEncryption)
        locationsSub = viewController.add(LocationsFeedListener { [weak self] in
            DispatchQueue.main.async {
                self?.locationsChanged()
            }
        })
        self.viewController = viewController
        return viewController
    }
    
    private func flattenConnectLocationList(_ connectLocationList: SdkConnectLocationList) -> [SdkConnectLocation] {
        
        var locations: [SdkConnectLocation] = []
        let len = connectLocationList.len()
        
        // ensure not an empty list
        if len > 0 {
            
            // loop
            for i in 0..<len {
                
                // unwrap connect location
                if let location = connectLocationList.get(i) {
                    
                    // append to the connect location array
                    locations.append(location)
                }
            }
        }
        
        return locations
        
    }
    
    private func handleLocations(_ result: SdkFilteredLocations) {
        
        let countries = result.countries.flatMap { flattenConnectLocationList($0) } ?? []
        let devices = result.devices.flatMap { flattenConnectLocationList($0) } ?? []
        let regions = result.regions.flatMap { flattenConnectLocationList($0) } ?? []
        let cities = result.cities.flatMap { flattenConnectLocationList($0) } ?? []
        let bestMatches = result.bestMatches.flatMap { flattenConnectLocationList($0) } ?? []
        
        var counts: [String: Int] = [:]
        for location in [countries, regions, cities, devices, bestMatches].joined() {
            if let id = location.connectLocationId?.string(), counts[id] == nil {
                counts[id] = Int(location.providerCount)
            }
        }

        self.providerCounts = counts
        self.providerCountries = countries
        self.providerDevices = devices
        self.providerRegions = regions
        self.providerCities = cities
        self.providerBestSearchMatches = bestMatches
        
    }

    private func clearLocations() {
        providerCounts = [:]
        providerCountries = []
        providerDevices = []
        providerRegions = []
        providerCities = []
        providerBestSearchMatches = []
    }

    // The controller's snapshot as it is now, not as the notification carried
    // it: a notification on its way here may answer a request a later one
    // replaced, and the snapshot is always the latest request's.
    private func locationsChanged() {
        guard let viewController, let snapshot = viewController.getSnapshot() else { return }
        if snapshot.showLocations, let locations = snapshot.locations {
            handleLocations(locations)
        } else {
            clearLocations()
        }
        feedNotice = snapshot.feedNotice
        if snapshot.state == SdkLocationsLoaded {
            lastQuery = snapshot.query
            finishRequest(.success(()))
        } else if snapshot.state == SdkLocationsError {
            finishRequest(.failure(ProviderListError.loadFailed))
        }
    }

    private func finishRequest(_ result: Result<Void, Error>) {
        providersLoading = false
        let finished = waiters
        waiters = []
        for waiter in finished {
            waiter.resume(returning: result)
        }
    }
    
    // Start and finish the provider fetch before an unrelated SDK refresh can
    // hold the extension's shared RPC lock. The refresh itself must return
    // promptly; ConnectViewModel owns its work away from the main thread.
    func loadForPresentation(refreshContractStatus: @MainActor () -> Void) async {
        let result = await filterLocations(searchQuery)
        guard !Task.isCancelled else { return }
        if case .failure(let error) = result, error is CancellationError { return }
        refreshContractStatus()
    }

    func filterLocations(_ query: String) async -> Result<Void, Error> {
        guard !Task.isCancelled else { return .failure(CancellationError()) }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let viewController = openViewController() else {
            return .failure(ProviderListError.noApi)
        }
        // An appearance, refresh and debounced edit share the request on its
        // way for their query. Another query replaces it, and its waiters
        // return canceled.
        if !(providersLoading && requestedQuery == query) {
            let superseded = waiters
            waiters = []
            for waiter in superseded {
                waiter.resume(returning: .failure(CancellationError()))
            }
            // the rows stay until the snapshot says otherwise; the debounced
            // search asks for any query but the one they answer once loaded
            if lastQuery != query {
                lastQuery = nil
            }
            requestedQuery = query
            providersLoading = true
            viewController.filterLocations(query)
        }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
    
    func setHomeVisible(_ visible: Bool) {
        refreshTicker.setVisible(visible)
    }

    private func performSearch(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query != self.lastQuery {
            // Cancel any previous search task
            currentSearchTask?.cancel()
            
            // Create a new search task
            currentSearchTask = Task {
                let _ = await filterLocations(query)
            }
        }
    }
    
}

enum ProviderListError: Error {
    // no network api to open the location list on
    case noApi
    // the controller's latest request failed
    case loadFailed
}

// Says the location list changed; the store reads the controller's state.
private final class LocationsFeedListener: NSObject, SdkFilteredLocationsListenerProtocol {
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func filteredLocationsChanged(_ locations: SdkFilteredLocations?, state: String?) {
        callback()
    }
}
