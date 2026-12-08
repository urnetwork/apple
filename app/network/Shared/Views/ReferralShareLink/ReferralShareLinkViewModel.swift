//
//  ReferSheetViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/01/03.
//

import Foundation
import URnetworkSdk

/**
 * A batch of newly observed referrals for the local network. `isFirst` marks
 * the crowning: the count went from zero to earned, which gets the full-screen
 * celebration; later batches get the gold snackbar.
 */
struct ReferralCelebration: Equatable {
    let joined: Int
    let isFirst: Bool
}

/// What the referral network card shows: the sdk's referral network state
/// (SdkReferralNetworkState*).
enum ReferralNetworkStatus: Equatable {
    /// not looked up yet, or a lookup with nothing shown is out
    case loading
    /// this network signed up with no referral network: Add referral code
    case notLinked
    /// the network this one signed up with, with Update
    case linked(name: String)
    /// the lookup failed: the failure with Try again
    /// (refreshReferralNetwork), and neither Add referral code nor Unlink
    case failed
}

/// Hears each change of the sdk's referral snapshot, on an sdk thread.
private class ReferralSnapshotChangeListener: NSObject, SdkReferralSnapshotListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func referralSnapshotChanged(_ snapshot: SdkReferralSnapshot?) {
        callback()
    }
}

/// Gets the outcome of one link or unlink (SdkReferralNetworkUpdateOutcome*),
/// once, on an sdk thread.
private class ReferralNetworkUpdateOutcomeCallback: NSObject, SdkReferralNetworkUpdateCallbackProtocol {
    private let callback: (String) -> Void
    init(callback: @escaping (String) -> Void) {
        self.callback = callback
    }
    func referralNetworkUpdated(_ outcome: String?) {
        callback(outcome ?? "")
    }
}

/**
 * The network's referral program, app-wide, for the signed-in device: the
 * sdk's ReferralCodeViewController (owner 2026-12-08: "Fix now, through the
 * SDK"). The sdk polls the code and its counts while the app is active
 * (setActive), keeps their load state (a failed poll after a read keeps the
 * figures), carries the terms with its display defaults, looks up the
 * referral network this network signed up with, and links and unlinks it.
 * This mirrors its snapshot into published values for the screens, which
 * draw them with their own words. The referral celebrations stay the app's.
 *
 * The controller opens on the device this was made with and closes on it
 * when this goes: one view model per signed-in device (MainView is rebuilt
 * for a new device).
 */
@MainActor
class ReferralLinkViewModel: ObservableObject {

    /// the network's code; nil until a read lands
    @Published private(set) var referralCode: String?
    /// the networks that signed up with the code: 0 until a read lands, so
    /// draw it by `load`
    @Published private(set) var totalReferrals: Int = 0
    /// the GiB/day the referrals earn: the sdk's paid referrals times the bonus
    @Published private(set) var earnedGiBPerDay: Int = 0
    /// the referral cap and bonus: the server's, or the sdk's display defaults
    /// while the server reports none
    @Published private(set) var terms: ReferralTerms
    /// what the code and its counts show: the sdk's load state (SdkReferralLoad*)
    @Published private(set) var load: SectionLoad = .loading
    /// the referral network this network signed up with
    @Published private(set) var referralNetwork: ReferralNetworkStatus = .loading
    /// a link or an unlink is in flight: the update sheet's actions wait
    @Published private(set) var referralNetworkUpdating: Bool = false

    /// the usage bar's referral row
    var referralBonusLine: ReferralBonusLine {
        .of(load: load, totalReferrals: totalReferrals, earnedGiBPerDay: earnedGiBPerDay)
    }

    /**
     * Referral celebrations, keyed off the count the last celebration (or the
     * baseline) left behind, persisted per network (the referral code is
     * stable and unique per network) so an increment observed on this device
     * celebrates exactly once. The first observation only records the
     * baseline: pre-existing referrals (reinstall, second device) are old
     * news, not a surprise.
     */
    @Published private(set) var pendingCelebration: ReferralCelebration?

    func clearCelebration() {
        // its observer (onChange in the tab views) calls this; write only on
        // an actual change so the clear cannot re-publish into itself
        guard pendingCelebration != nil else { return }
        pendingCelebration = nil
    }

    private func maybeCelebrate(code: String, count: Int) {
        guard !code.isEmpty else { return }

        let defaults = UserDefaults.standard
        let key = "referral.celebratedCount.\(code)"

        guard defaults.object(forKey: key) != nil else {
            // first observation for this network on this device: baseline only
            defaults.set(count, forKey: key)
            return
        }

        let previous = defaults.integer(forKey: key)
        if count > previous {
            if let pending = pendingCelebration {
                // an unseen celebration is still up: fold the new arrivals in
                pendingCelebration = ReferralCelebration(
                    joined: pending.joined + (count - previous),
                    isFirst: pending.isFirst
                )
            } else {
                pendingCelebration = ReferralCelebration(
                    joined: count - previous,
                    isFirst: previous == 0
                )
            }
            defaults.set(count, forKey: key)
        } else if count < previous {
            // referrals can be unlinked; re-baseline quietly
            defaults.set(count, forKey: key)
        }
    }

    // the controller is closed on the device that opened it
    private let device: SdkDeviceRemote
    private let viewController: SdkReferralCodeViewController?
    private var snapshotSub: SdkSubProtocol?
    private var active = false

    init(device: SdkDeviceRemote) {
        self.device = device
        let viewController = device.openReferralCodeViewController()
        self.viewController = viewController
        terms = ReferralTerms(viewController?.getSnapshot() ?? SdkReferralSnapshot())
        // each change, heard on an sdk thread, is drawn on the main thread
        // from the snapshot as it is by then
        snapshotSub = viewController?.add(ReferralSnapshotChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.readSnapshot()
                }
            }
        })
        readSnapshot()
    }

    deinit {
        snapshotSub?.close()
        if let viewController {
            device.close(viewController)
        }
    }

    /// The sdk polls while the app is in the foreground: it reads now, then on
    /// its own interval, until inactive.
    func setActive(_ nextActive: Bool) {
        guard active != nextActive else {
            return
        }
        active = nextActive
        if active {
            viewController?.start()
        } else {
            viewController?.stop()
        }
    }

    /// Reads the code and its counts now: Try again after a failure (which
    /// shows loading while the read is out), and the screens' refresh.
    func retry() {
        viewController?.retry()
    }

    /// Looks up the referral network: as the Referrals screen and the update
    /// sheet open, and as the card's Try again.
    func refreshReferralNetwork() {
        viewController?.refreshReferralNetwork()
    }

    /**
     * Links the referral network of the typed code; the sdk normalizes it.
     * `onOutcome` gets the sdk's outcome (SdkReferralNetworkUpdateOutcome*) on
     * the main thread. Returns false, and never calls `onOutcome`, when the sdk
     * refuses: an incomplete code, or a link or unlink already in flight.
     */
    @discardableResult
    func updateReferralNetwork(code: String, onOutcome: @escaping @MainActor (String) -> Void) -> Bool {
        viewController?.updateReferralNetwork(code, callback: Self.outcomeCallback(onOutcome)) ?? false
    }

    /// Unlinks the referral network, as `updateReferralNetwork` links one. The
    /// sdk refuses unless a referral network is linked and nothing is in flight.
    @discardableResult
    func unlinkReferralNetwork(onOutcome: @escaping @MainActor (String) -> Void) -> Bool {
        viewController?.unlinkReferralNetwork(Self.outcomeCallback(onOutcome)) ?? false
    }

    private static func outcomeCallback(_ onOutcome: @escaping @MainActor (String) -> Void) -> ReferralNetworkUpdateOutcomeCallback {
        ReferralNetworkUpdateOutcomeCallback { outcome in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    onOutcome(outcome)
                }
            }
        }
    }

    /// Draws the controller's snapshot as it is now. New referrals celebrate
    /// once their count has been read.
    private func readSnapshot() {
        guard let snapshot = viewController?.getSnapshot() else {
            return
        }
        let nextLoad = Self.sectionLoad(snapshot.loadState)
        if nextLoad != load {
            load = nextLoad
        }
        let code = snapshot.referralCode
        let nextCode: String? = code.isEmpty ? nil : code
        if nextCode != referralCode {
            referralCode = nextCode
        }
        let total = Int(snapshot.totalReferrals)
        if total != totalReferrals {
            totalReferrals = total
        }
        let earned = Int(snapshot.earnedGibPerDay)
        if earned != earnedGiBPerDay {
            earnedGiBPerDay = earned
        }
        let nextTerms = ReferralTerms(snapshot)
        if nextTerms != terms {
            terms = nextTerms
        }
        let nextNetwork = Self.referralNetworkStatus(snapshot.referralNetworkState, name: snapshot.referralNetworkName)
        if nextNetwork != referralNetwork {
            referralNetwork = nextNetwork
        }
        if snapshot.referralNetworkUpdating != referralNetworkUpdating {
            referralNetworkUpdating = snapshot.referralNetworkUpdating
        }
        if snapshot.loadState == SdkReferralLoadLoaded {
            maybeCelebrate(code: code, count: total)
        }
    }

    /// The sections' load for the sdk's load state.
    private static func sectionLoad(_ loadState: String) -> SectionLoad {
        switch loadState {
        case SdkReferralLoadLoaded:
            return .loaded
        case SdkReferralLoadFailed:
            return .failed
        default:
            return .loading
        }
    }

    /// The card's state for the sdk's referral network state.
    private static func referralNetworkStatus(_ state: String, name: String) -> ReferralNetworkStatus {
        switch state {
        case SdkReferralNetworkStateNone:
            return .notLinked
        case SdkReferralNetworkStateLinked:
            return .linked(name: name)
        case SdkReferralNetworkStateFailed:
            return .failed
        default:
            return .loading
        }
    }
}
