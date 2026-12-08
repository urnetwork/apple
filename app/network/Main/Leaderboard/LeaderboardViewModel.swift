//
//  LeaderboardViewModel.swift
//  app
//
//  Created by Stuart Kuentzel on 2025/05/21.
//
import Foundation
import SwiftUI
import URnetworkSdk

/// Hears each change of the Data tab's list (a read started or answered), on
/// an sdk thread.
private class DataLeaderboardChangeListener: NSObject, SdkDataLeaderboardListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func dataLeaderboardChanged() {
        callback()
    }
}

extension LeaderboardView {

    /**
     * The Data tab. Its list is the sdk's DataLeaderboardViewController
     * (owner 2026-12-08: "Fix now, through the SDK"), opened on the signed-in
     * device and closed on it when this goes: the read and its load state (a
     * failed read with nothing shown is a failure with Try again, never an
     * empty list). The network's own ranking and its visibility switch stay
     * here.
     */
    @MainActor
    class ViewModel: ObservableObject {

        private let urApiService: UrApiServiceProtocol

        // the controller is closed on the device that opened it
        private let device: SdkDeviceRemote
        private let dataViewController: SdkDataLeaderboardViewController?
        private var dataSub: SdkSubProtocol?

        private var isLoadingRanking = true
        private var isApplyingRankingState = false
        private var lastSavedNetworkRankingPublic = false

        @Published var networkRankingPublic: Bool = false {
            didSet {
                guard !isLoadingRanking, !isApplyingRankingState else { return }
                guard oldValue != networkRankingPublic else { return }
                Task {
                    await setNetworkRankingPublic(networkRankingPublic, previousValue: oldValue)
                }
            }
        }

        @Published private(set) var leaderboardEarners: [LeaderboardEntry] = []
        /// what the list shows: the sdk's load state (SdkDataLeaderboardLoad*)
        @Published private(set) var leaderboardLoad: SectionLoad = .loading

        @Published private(set) var networkRank: Int = 0
        @Published private(set) var netProvidedFormatted: String = ""

        @Published private(set) var isLoading: Bool = false
        @Published private(set) var isInitializing: Bool = true

        @Published private(set) var isSettingRankingVisibility: Bool = false

        init(apiService: UrApiServiceProtocol, device: SdkDeviceRemote) {
            self.urApiService = apiService
            self.device = device
            let dataViewController = device.openDataLeaderboardViewController()
            self.dataViewController = dataViewController
            // each change, heard on an sdk thread, is drawn on the main thread
            // from the list as it is by then
            dataSub = dataViewController?.add(DataLeaderboardChangeListener { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.readLeaderboard()
                    }
                }
            })
            // reads the list unless it is loaded
            dataViewController?.start()
            readLeaderboard()

            Task {
                await fetchRanking()
            }

        }

        deinit {
            dataSub?.close()
            if let dataViewController {
                device.close(dataViewController)
            }
        }

        /// Pull to refresh: the list (the sdk reads it again) and the
        /// network's own ranking.
        func fetchLeaderboardData() async {
            dataViewController?.refresh()
            await fetchRanking()
        }

        /// Try again for the list.
        func retryLeaderboard() {
            dataViewController?.refresh()
        }

        private func fetchRanking() async {

            if isLoading {
                return
            }

            self.isLoading = true

            if case .failure(let rankingError) = await getRanking() {
                print("Ranking error: \(rankingError)")
            }

            self.isLoading = false
            if self.isInitializing {
                self.isInitializing = false
            }

        }

        private func getRanking() async -> Result<Void, Error> {

            do {
                defer {
                    self.isLoadingRanking = false
                }
                
                let result = try await urApiService.getLeaderboardRanking()

                if let networkRanking = result.networkRanking {
                    self.lastSavedNetworkRankingPublic = networkRanking.leaderboardPublic
                    self.applyNetworkRankingPublicState(networkRanking.leaderboardPublic)
                    self.networkRank = networkRanking.leaderboardRank
                    self.netProvidedFormatted = formatMiB(mib: networkRanking.netMiBCount)
                }

                return .success(())

            } catch (let error) {
                print("get network ranking error \(error)")

                return .failure(error)
            }

        }

        /// Draws the controller's list and its load state as they are now.
        private func readLeaderboard() {
            guard let vc = dataViewController else {
                return
            }
            let load: SectionLoad
            switch vc.getLoad() {
            case SdkDataLeaderboardLoadLoaded:
                load = .loaded
            case SdkDataLeaderboardLoadFailed:
                load = .failed
            default:
                load = .loading
            }
            if load != leaderboardLoad {
                leaderboardLoad = load
            }
            var earners: [LeaderboardEntry] = []
            if let list = vc.getEarners() {
                for i in 0..<list.len() {
                    if let earner = list.get(i) {
                        earners.append(
                            LeaderboardEntry(
                                networkId: earner.networkId,
                                networkName: earner.networkName,
                                netProvided: formatMiB(mib: earner.netMiBCount),
                                rank: i,
                                isPublic: earner.isPublic,
                                containsProfanity: earner.containsProfanity
                            ))
                    }
                }
            }
            leaderboardEarners = earners
        }

        func setNetworkRankingPublic(_ isPublic: Bool) async -> Result<Void, Error> {
            await setNetworkRankingPublic(isPublic, previousValue: nil)
        }

        private func setNetworkRankingPublic(_ isPublic: Bool, previousValue: Bool?) async -> Result<Void, Error> {

            if self.isSettingRankingVisibility {
                applyNetworkRankingPublicState(previousValue ?? lastSavedNetworkRankingPublic)
                return .failure(SetRankingVisibilityError.isLoading)
            }

            self.isSettingRankingVisibility = true

            do {
                
                try await urApiService.setNetworkRankingPublic(isPublic)
                lastSavedNetworkRankingPublic = isPublic
                
                // the list shows the network's name, or hides it
                dataViewController?.refresh()

                self.isSettingRankingVisibility = false

                return .success(())

            } catch (let error) {
                print("set ranking visibility error \(error)")

                applyNetworkRankingPublicState(previousValue ?? lastSavedNetworkRankingPublic)
                self.isSettingRankingVisibility = false

                return .failure(error)
            }

        }

        private func applyNetworkRankingPublicState(_ value: Bool) {
            isApplyingRankingState = true
            networkRankingPublic = value
            isApplyingRankingState = false
        }

    }

}
