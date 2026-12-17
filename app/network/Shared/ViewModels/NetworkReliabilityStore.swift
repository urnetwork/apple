//
//  NetworkReliabilityViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 8/26/25.
//

import Foundation
import URnetworkSdk

/// A country whose providers earn more for their reliability, with its multiplier.
struct NetworkReliabilityCountry: Equatable {
    let countryLocationId: String
    let country: String
    let reliabilityMultiplier: Double
}

/// The network reliability window as the earnings screens draw it: plain
/// values, read off the main actor (`init(window:)`). The window is a gomobile
/// object and each of its values is a call into the sdk: the store published the
/// window itself, and `NetworkReliabilityView`'s init read its lists one item at
/// a time, its chart runs and its countries on the main actor, at each poll and
/// at every rebuild of the screens that hold it. The Android app had the main
/// thread inside the window's read when the system declared it not responding
/// (factury crash/android A23); this is the same read.
struct NetworkReliabilityReading: Equatable {
    let meanReliabilityWeight: Double
    /// The reliability weight of each bucket, oldest first.
    let reliabilityWeights: [Double]
    /// The client count of each bucket, oldest first.
    let clientCounts: [Int]
    /// How the window's buckets draw (sdk ReliabilityChart): the stretches each
    /// series draws as one line, and the excused ones, a network-wide event
    /// that counts against no one.
    let drawRuns: [Range<Int>]
    let excusedRuns: [Range<Int>]
    let showExcusedLegend: Bool
    /// The countries whose multiplier is above 1, in the window's order.
    let countryMultipliers: [NetworkReliabilityCountry]

    /// Reads every value the screens draw from `window`. Never on the main actor.
    init(window: SdkReliabilityWindow) {
        meanReliabilityWeight = window.meanReliabilityWeight
        reliabilityWeights = window.reliabilityWeights.map { floatListToArray($0) } ?? []
        clientCounts = window.clientCounts.map { intListToArray($0) } ?? []
        let chart = SdkReliabilityChartOf(window)
        drawRuns = reliabilityChartRanges(chart?.drawRuns)
        excusedRuns = reliabilityChartRanges(chart?.excusedRuns)
        showExcusedLegend = chart?.showExcusedLegend ?? false
        var countries: [NetworkReliabilityCountry] = []
        if let list = window.countryMultipliers {
            for i in 0..<list.len() {
                guard let countryMultiplier = list.get(i), countryMultiplier.reliabilityMultiplier > 1.0 else {
                    continue
                }
                countries.append(NetworkReliabilityCountry(
                    countryLocationId: countryMultiplier.countryLocationId?.string() ?? countryMultiplier.country,
                    country: countryMultiplier.country,
                    reliabilityMultiplier: countryMultiplier.reliabilityMultiplier
                ))
            }
        }
        countryMultipliers = countries
    }
}

/// The runs of a reliability chart (sdk ReliabilityChartRunList) as ranges of
/// bucket indexes.
private func reliabilityChartRanges(_ runs: SdkReliabilityChartRunList?) -> [Range<Int>] {
    guard let runs else {
        return []
    }
    var ranges: [Range<Int>] = []
    for i in 0..<runs.len() {
        if let run = runs.get(i), run.startIndex < run.endIndex {
            ranges.append(run.startIndex..<run.endIndex)
        }
    }
    return ranges
}

@MainActor
class NetworkReliabilityStore: ObservableObject {
    
    let api: UrApiServiceProtocol
    @Published private(set) var isFetchingReliabilityWindow = false
    /// The last reading of the network's reliability window, made off the main actor.
    @Published private(set) var reliabilityWindow: NetworkReliabilityReading?
    
    private var pollingTimer: Timer?
    private var pollingInterval: TimeInterval = 60.0 // poll every minute
    private var active = false
    
    init(api: UrApiServiceProtocol) {
        self.api = api
    }

    deinit {
        pollingTimer?.invalidate()
    }

    func setActive(_ nextActive: Bool) {
        guard active != nextActive else {
            return
        }
        active = nextActive
        if active {
            startPolling()
        } else {
            stopPolling()
        }
    }
    
    private func startPolling() {
        guard active, pollingTimer == nil else {
            return
        }
        Task {
            
            await getNetworkReliability()
            guard active, pollingTimer == nil else {
                return
            }
            
            // Set up timer for subsequent fetches
            pollingTimer = Timer.scheduledTimer(withTimeInterval: pollingInterval, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.active else {
                        return
                    }
                    await self.getNetworkReliability()
                }
            }
        }
    }

    private func stopPolling() {
        pollingTimer?.invalidate()
        pollingTimer = nil
    }
    
    func getNetworkReliability() async {
        
        if (isFetchingReliabilityWindow) {
            return
        }
        
        isFetchingReliabilityWindow = true
        
        do {
            let result = try await api.getNetworkReliability()
            
            if result.error != nil {
                isFetchingReliabilityWindow = false
                return
            }
            
            // the window and every value of it are calls into the sdk: read
            // them off the main actor and publish the plain reading
            let window = result.reliabilityWindow
            reliabilityWindow = await Task.detached(priority: .userInitiated) { () -> NetworkReliabilityReading? in
                window.map { NetworkReliabilityReading(window: $0) }
            }.value
            
            isFetchingReliabilityWindow = false
        } catch (let error) {
            print("Error fetching reliability window: \(error)")
            isFetchingReliabilityWindow = false
        }
        
    }
    
}
