//
//  Top200ClaimStore.swift
//  URnetwork
//
//  The signed-in device's one-tap Top 200 claim (sdk SnFleetClaimViewController):
//  one for the app, opened as soon as a device is signed in and kept while the
//  app runs, whatever window is up. It renews the spot and signs this device's
//  binding, so it isn't a screen's own. The Top 200 screen and the Earnings tile
//  draw its newest snapshot, and it keeps the claim's one notification.
//

import Combine
import Foundation
import URnetworkSdk

@MainActor
final class Top200ClaimStore: ObservableObject {

    @Published private(set) var info = Top200ClaimInfo()

    private let makeClaim: @MainActor (AnyObject) -> Top200Claiming?
    private let notice: Top200ClaimNotice

    private var claim: Top200Claiming?
    /// the signed-in device `claim` is for
    private weak var device: AnyObject?
    /// the signed-in device followed (follow)
    private var following: AnyCancellable?
    // each close advances it, so a hop for a closed claim is dropped
    private var generation = 0

    // the views that show the claim now, the app in front, and what the claim
    // was last told of the two
    private var visibleViews: Set<UUID> = []
    private var presentationActive = false
    private var toldVisible = false

    init(
        notice: Top200ClaimNotice? = nil,
        makeClaim: @escaping @MainActor (AnyObject) -> Top200Claiming? = { device in
            (device as? SdkDeviceRemote).flatMap { SdkTop200Claim(device: $0, store: .shared) }
        }
    ) {
        self.notice = notice ?? Top200ClaimNotice()
        self.makeClaim = makeClaim
    }

    // MARK: the signed-in device

    /// Follows the signed-in device, DeviceManager's, from the one signed in
    /// now, for as long as this lives.
    func follow<Device: AnyObject, Devices: Publisher>(
        _ devices: Devices
    ) where Devices.Output == Device?, Devices.Failure == Never {
        following = devices.sink { [weak self] device in
            self?.signedIn(device)
        }
    }

    /// The device signed in now: the same one keeps its claim, none ends it,
    /// and another one gets its own.
    func signedIn(_ device: AnyObject?) {
        if let device, device === self.device {
            return
        }
        close()
        self.device = device
        guard let device, let claim = makeClaim(device) else {
            return
        }
        self.claim = claim
        let generation = self.generation
        // the hop reads the newest snapshot, so a late one replaces no newer
        claim.onChange { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update(generation: generation)
                }
            }
        }
        tellVisible()
        update(generation: generation)
    }

    /// The account signs out: its claim ends, and its notification goes, as
    /// the app's others do. The next sign-in's first snapshot posts it again.
    func signedOut() {
        close()
        notice.takeBack()
    }

    private func close() {
        generation += 1
        claim?.close()
        claim = nil
        toldVisible = false
        let closed = Top200ClaimInfo()
        if info != closed {
            info = closed
        }
    }

    private func update(generation: Int) {
        guard generation == self.generation, let claim else {
            return
        }
        let next = claim.info
        if next != info {
            info = next
        }
        notice.follow(known: next.remindKnown, atMillis: next.remindAtMillis)
    }

    // MARK: what shows

    /// A view that shows the claim appeared, or is gone: the Top 200 screen,
    /// and the Earnings tile.
    func setVisible(_ visible: Bool, view: UUID) {
        if visible {
            visibleViews.insert(view)
        } else {
            visibleViews.remove(view)
        }
        tellVisible()
    }

    /// The app came to the front, or left it.
    func setPresentationActive(_ active: Bool) {
        presentationActive = active
        tellVisible()
        if active {
            claim?.checkNow()
        }
    }

    private func tellVisible() {
        let visible = presentationActive && !visibleViews.isEmpty
        guard let claim, visible != toldVisible else {
            return
        }
        toldVisible = visible
        claim.setScreenVisible(visible)
    }

    // MARK: the actions

    func tap() {
        claim?.tap()
    }

    func submitWalletSignature(_ signature: String) {
        claim?.submitWalletSignature(signature)
    }

    func leave() {
        claim?.leave()
    }

    func rejoin() {
        claim?.rejoin()
    }
}
