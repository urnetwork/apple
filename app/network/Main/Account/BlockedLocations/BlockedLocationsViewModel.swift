//
//  BlockedLocationsViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 7/29/25.
//

import Foundation
import SwiftUI
import URnetworkSdk

extension BlockedLocationsView {

    /**
     * The blocked locations screen, drawn from the sdk's
     * BlockedLocationsViewController: the network's blocked locations, the
     * countries a block can add (every provider country not blocked yet,
     * matched by the sheet's search, whatever the location list's search or
     * post-quantum filter), and the blocks and unblocks with their errors.
     * This only publishes the controller's snapshot and says its errors.
     */
    @MainActor
    class ViewModel: ObservableObject {

        @Published private(set) var isInitializing: Bool = true
        @Published private(set) var isLoading: Bool = false
        @Published private(set) var isProcessingLocation: Bool = false
        @Published var processingErrorMsg: LocalizedStringKey? = nil
        /// the list could not be fetched, so an empty list is unknown, not "no blocked locations"
        @Published private(set) var loadFailed: Bool = false
        @Published private(set) var blockedLocations: [SdkBlockedLocation] = []
        
        @Published var displayProviderSheet: Bool = false
        @Published var searchCountry: String = "" {
            didSet {
                controller?.setCandidateQuery(searchCountry)
            }
        }
        
        /// the countries a block can add, and what their list says over them
        /// (SdkLocationsFeedNotice*)
        @Published private(set) var availableCountries: [SdkConnectLocation] = []
        @Published private(set) var candidatesNotice: String = SdkLocationsFeedNoticeLoading

        let blockLocationErrorMsg: LocalizedStringKey =
            "Blocked location could not be added. Please try again later."
        let unblockLocationErrorMsg: LocalizedStringKey =
            "Blocked location could not be removed. Please try again later."

        /// how long a processing error stays up
        private let processingErrorSeconds: TimeInterval
        private var controller: SdkBlockedLocationsViewController?
        private var controllerSub: SdkSubProtocol?

        init(
            api: UrApiServiceProtocol,
            processingErrorSeconds: TimeInterval = 5
        ) {
            self.processingErrorSeconds = processingErrorSeconds
            guard let controller = api.openBlockedLocationsViewController() else {
                // no api: nothing can load
                isInitializing = false
                loadFailed = true
                candidatesNotice = SdkLocationsFeedNoticeFailed
                return
            }
            self.controller = controller
            controllerSub = controller.add(BlockedLocationsChangeListener { [weak self] in
                DispatchQueue.main.async {
                    self?.publish()
                }
            })
            controller.start()
        }

        deinit {
            controllerSub?.close()
            controller?.close()
        }

        private func publish() {
            guard let snapshot = controller?.getSnapshot() else {
                return
            }
            blockedLocations = Self.flatten(snapshot.blockedLocations)
            isLoading = snapshot.blockedState == SdkBlockedLocationsStateLoading
            loadFailed = snapshot.blockedState == SdkBlockedLocationsStateFailed
            if !isLoading {
                isInitializing = false
            }
            isProcessingLocation = snapshot.processing
            availableCountries = Self.flatten(snapshot.candidates)
            candidatesNotice = snapshot.candidatesNotice
            // the errors the screen says itself; the list's own failure
            // shows in place of the list
            switch snapshot.error {
            case SdkBlockedLocationsErrorBlockFailed:
                setProcessingError(blockLocationErrorMsg)
                controller?.clearError()
            case SdkBlockedLocationsErrorUnblockFailed:
                setProcessingError(unblockLocationErrorMsg)
                controller?.clearError()
            default:
                break
            }
        }

        private static func flatten(_ list: SdkBlockedLocationsList?) -> [SdkBlockedLocation] {
            guard let list else { return [] }
            return (0..<list.len()).compactMap { list.get($0) }
        }

        private static func flatten(_ list: SdkConnectLocationList?) -> [SdkConnectLocation] {
            guard let list else { return [] }
            return (0..<list.len()).compactMap { list.get($0) }
        }

        func fetchBlockedLocations() {
            controller?.refresh()
        }
        
        func blockLocation(_ location: SdkConnectLocation) {
            controller?.block(location)
        }

        func removeFromList(_ location: SdkBlockedLocation) {
            controller?.unblock(location)
        }

        private func setProcessingError(_ msg: LocalizedStringKey?) {
            processingErrorMsg = msg

            DispatchQueue.main.asyncAfter(deadline: .now() + processingErrorSeconds) { [weak self] in
                self?.processingErrorMsg = nil
            }

        }

    }
}

// Says the blocked locations screen changed; the view model reads the
// controller's snapshot.
private final class BlockedLocationsChangeListener: NSObject, SdkBlockedLocationsListenerProtocol {
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func blockedLocationsChanged() {
        callback()
    }
}
