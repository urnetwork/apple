//
//  PointsLeaderboardStore.swift
//  URnetwork
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * One ranked network as the list renders it: a value copy of the sdk row
 * (the sdk re-emits fresh proxies on every event), with the preformatted
 * texts the sdk fills in. `displayName` is empty when the row is anonymous;
 * the screen then shows its localized "Anonymous". `emojiTag` shows either way.
 * Rows are identified by `position`, the 1-based rank in the current sort
 * (no ties): it is what the list scrolls to and what the indicator reads. A
 * server that does not yet send positions leaves them 0; those rows fall
 * back to the network id, the same key the sdk merges by.
 */
struct PointsLeaderboardRowItem: Identifiable, Equatable {
    let position: Int64
    let networkId: String
    let displayName: String
    let anonymous: Bool
    let emojiTag: String
    let totalPointsText: String
    let blocksWithPointsText: String
    let streakText: String
    let longestStreakText: String
    let rankPointsText: String
    let rankBlocksText: String
    let rankStreakText: String

    /// the scroll id: "p:<position>", or "n:<networkId>" without a position
    var id: String {
        PointsLeaderboardRowItem.scrollId(position: position, networkId: networkId)
    }

    static func scrollId(position: Int64, networkId: String) -> String {
        if position > 0 {
            return "p:\(position)"
        }
        return "n:" + networkId
    }

    init(_ row: SdkPointsLeaderboardRow) {
        position = row.position
        networkId = row.networkId?.idStr ?? ""
        displayName = row.displayName
        anonymous = row.anonymous
        emojiTag = row.emojiTag
        totalPointsText = row.totalPointsText
        blocksWithPointsText = row.blocksWithPointsText
        streakText = row.streakText
        longestStreakText = row.longestStreakText
        rankPointsText = row.rankPointsText
        rankBlocksText = row.rankBlocksText
        rankStreakText = row.rankStreakText
    }
}

/// The caller's own row (always its own name) and its opt-in flag.
struct PointsLeaderboardMeItem: Equatable {
    let row: PointsLeaderboardRowItem?
    let isPublic: Bool
}

/**
 * What the indicator's drag label says for a rank, from the sdk's shared
 * helper so every platform agrees: the rank, the population and the tier
 * (one of `SdkPointsLeaderboardTier*`) with its percent for the "Top n%" tiers.
 */
struct PointsLeaderboardScrollLabel: Equatable {
    let rank: Int64
    let total: Int64
    let tier: Int
    let tierPercent: Int

    init(_ parts: SdkPointsLeaderboardScrollLabelParts) {
        rank = parts.rank
        total = parts.total
        tier = parts.tier
        tierPercent = parts.tierPercent
    }
}

private class PointsLeaderboardListener: NSObject, SdkPointsLeaderboardListenerProtocol {
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func pointsLeaderboardChanged() {
        callback()
    }
}

/// The line for a failed change of the caller's own row: a refusal in the
/// server's words, any other failure by the sdk's kind of it, never its own
/// text (owner 2026-12-15, decision 5). Each change sets a state, so trying
/// again after a lost answer is safe and has no line of its own.
private func pointsLeaderboardChangeFailureText(_ error: Error) -> String {
    apiFailureText(error, failed: sidecarText("something_went_wrong"))
}

/// completes with the error message, or nil on success
private class SetPointsPublicCallback: NSObject, SdkSetPointsLeaderboardPublicCallbackProtocol {
    private let completion: (String?) -> Void

    init(completion: @escaping (String?) -> Void) {
        self.completion = completion
    }

    func result(_ result: SdkSetPointsLeaderboardPublicResult?, err: Error?) {
        if let err {
            completion(pointsLeaderboardChangeFailureText(err))
        } else if let error = result?.error {
            completion(pointsLeaderboardChangeFailureText(ApiRefusedError(message: error.message)))
        } else if result == nil {
            completion(sidecarText("something_went_wrong"))
        } else {
            completion(nil)
        }
    }
}

/// completes with the stored tag, or the error message
private class SetEmojiTagCallback: NSObject, SdkSetEmojiTagCallbackProtocol {
    private let completion: (Result<String, PointsLeaderboardActionError>) -> Void

    init(completion: @escaping (Result<String, PointsLeaderboardActionError>) -> Void) {
        self.completion = completion
    }

    func result(_ result: SdkSetEmojiTagResult?, err: Error?) {
        if let err {
            completion(.failure(.message(pointsLeaderboardChangeFailureText(err))))
        } else if let error = result?.error {
            completion(.failure(.message(pointsLeaderboardChangeFailureText(ApiRefusedError(message: error.message)))))
        } else if let result {
            completion(.success(result.emojiTag))
        } else {
            completion(.failure(.message(sidecarText("something_went_wrong"))))
        }
    }
}

enum PointsLeaderboardActionError: Error {
    case message(String)

    var text: String {
        switch self {
        case .message(let message):
            return message
        }
    }
}

/**
 * The Points tab of the leaderboard. Every row, rank and page comes from the
 * sdk's PointsLeaderboardViewController (android/POINTSLEADERBOARD.md); this
 * only mirrors its state into SwiftUI and forwards the sort, load-more and
 * refresh intents. Opting in and the emoji tag go through the controller too
 * (setPublic, setEmojiTag; owner 2026-12-08: "Fix now, through the SDK"): it
 * shows the changed value in its `me` from the tap until a page asked after
 * the change lands, puts the server's value back on failure, and reads the
 * rows again itself. Its `me` is the one source of the "Show my network name"
 * switch on every tab, the Protocol card's included.
 */
@MainActor
class PointsLeaderboardStore: ObservableObject {
    @Published private(set) var rows: [PointsLeaderboardRowItem] = []
    @Published private(set) var sort: String = SdkPointsLeaderboardSortPoints
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var isEndReached: Bool = false
    /// the first page has landed (rows, an empty end, or an error)
    @Published private(set) var hasLoaded: Bool = false
    /// the line for the controller's last request error; empty when the last
    /// page landed
    @Published private(set) var errorMessage: String = ""
    @Published private(set) var totalRanked: Int64 = 0
    @Published private(set) var latestEpoch: Int64 = 0
    /// the loaded window's first and last ranks (0 while empty)
    @Published private(set) var firstLoadedPosition: Int64 = 0
    @Published private(set) var lastLoadedPosition: Int64 = 0
    /// ranks exist above the window (after a seek) or below it
    @Published private(set) var hasMoreBefore: Bool = false
    @Published private(set) var hasMoreAfter: Bool = false
    @Published private(set) var me: PointsLeaderboardMeItem? = nil
    /// the network's opt-in, the controller's `me`
    @Published private(set) var isPointsPublic: Bool = false
    /// the network's emoji tag, the controller's `me`
    @Published private(set) var emojiTag: String = ""
    /// a change of the opt-in or of the tag is out, the controller's
    @Published private(set) var isSettingPublic: Bool = false
    @Published private(set) var isSavingEmojiTag: Bool = false
    /// a one-shot error from the opt-in toggle or the emoji save, for an alert
    @Published var actionError: String? = nil

    // the controller must be closed on the device that opened it, so the
    // owner is tracked across device changes (same discipline as the peers
    // and provider locations stores)
    private var device: SdkDeviceRemote?
    private var viewController: SdkPointsLeaderboardViewController?
    private var sub: SdkSubProtocol?
    // the views holding the controller open (open, close)
    private var holders: Set<Holder> = []

    /**
     * Opens the controller on `device`. The same device keeps its controller;
     * a different one (or none) closes it and opens a new one.
     */
    func attach(device: SdkDeviceRemote?) {
        if let device, device === self.device, viewController != nil {
            return
        }
        detach()
        self.device = device
        guard let device else {
            return
        }
        let vc = device.openPointsLeaderboardViewController()
        self.viewController = vc
        self.sub = vc?.add(PointsLeaderboardListener { [weak self] in
            // the sdk calls from its own thread; state is read on main
            DispatchQueue.main.async {
                self?.readState()
            }
        })
        vc?.start()
        readState()
    }

    /// The views that hold the controller open.
    enum Holder: Hashable {
        /// the Points tab of the ranking
        case pointsTab
        /// the network's own standing beside the ranking (regular width)
        case ownNetwork
        /// the Protocol tab's own-status card, whose "Show my network name"
        /// switch is this one (points_leaderboard_public covers both boards)
        case protocolCard
    }

    /**
     * Holds the controller open for `holder`; it closes once no holder is
     * left. Two views share it (the Points tab, the network's own standing),
     * so either may appear or go first, and a repeated call changes nothing.
     */
    func open(_ holder: Holder, device: SdkDeviceRemote?) {
        holders.insert(holder)
        attach(device: device)
    }

    func close(_ holder: Holder) {
        holders.remove(holder)
        if holders.isEmpty {
            detach()
        }
    }

    /// The device changed: the controller moves to it while a view holds it.
    func deviceChanged(device: SdkDeviceRemote?) {
        if !holders.isEmpty {
            attach(device: device)
        }
    }

    func detach() {
        sub?.close()
        sub = nil
        if let viewController {
            if let device {
                device.close(viewController)
            } else {
                viewController.close()
            }
        }
        viewController = nil
        device = nil
    }

    /**
     * Mirrors the controller into published state. Rows are compared by
     * value and only assigned when something changed, so a no-op event does
     * not re-render the whole list.
     */
    private func readState() {
        guard let vc = viewController else {
            return
        }
        var next: [PointsLeaderboardRowItem] = []
        if let list = vc.getRows() {
            for i in 0..<list.len() {
                if let row = list.get(i) {
                    next.append(PointsLeaderboardRowItem(row))
                }
            }
        }
        if next != rows {
            rows = next
        }
        let nextSort = vc.getSort()
        if nextSort != sort {
            sort = nextSort
        }
        let loading = vc.isLoading()
        if loading != isLoading {
            isLoading = loading
        }
        let end = vc.isEndReached()
        if end != isEndReached {
            isEndReached = end
        }
        // the controller keeps only its error's text, which no screen shows
        let error = vc.getErrorMessage().isEmpty ? "" : sidecarText("something_went_wrong")
        if error != errorMessage {
            errorMessage = error
        }
        let ranked = vc.getTotalRanked()
        if ranked != totalRanked {
            totalRanked = ranked
        }
        let epoch = vc.getLatestEpoch()
        if epoch != latestEpoch {
            latestEpoch = epoch
        }
        let first = vc.firstLoadedPosition()
        if first != firstLoadedPosition {
            firstLoadedPosition = first
        }
        let last = vc.lastLoadedPosition()
        if last != lastLoadedPosition {
            lastLoadedPosition = last
        }
        let before = vc.hasMoreBefore()
        if before != hasMoreBefore {
            hasMoreBefore = before
        }
        let after = vc.hasMoreAfter()
        if after != hasMoreAfter {
            hasMoreAfter = after
        }
        let meItem = vc.getMe().map { me in
            PointsLeaderboardMeItem(
                row: me.row.map { PointsLeaderboardRowItem($0) },
                isPublic: me.pointsLeaderboardPublic
            )
        }
        if meItem != me {
            me = meItem
        }
        if let meItem {
            if meItem.isPublic != isPointsPublic {
                isPointsPublic = meItem.isPublic
            }
            let tag = meItem.row?.emojiTag ?? ""
            if tag != emojiTag {
                emojiTag = tag
            }
        }
        let settingPublic = vc.isSettingPublic()
        if settingPublic != isSettingPublic {
            isSettingPublic = settingPublic
        }
        let savingEmojiTag = vc.isSavingEmojiTag()
        if savingEmojiTag != isSavingEmojiTag {
            isSavingEmojiTag = savingEmojiTag
        }
        if !loading && (!next.isEmpty || end || !error.isEmpty) && !hasLoaded {
            hasLoaded = true
        }
    }

    /// Switches the sort; the controller clears its rows and reloads.
    func selectSort(_ sort: String) {
        if sort == self.sort || !SdkIsPointsLeaderboardSort(sort) {
            return
        }
        // reflect the chip immediately; the controller confirms on its event
        self.sort = sort
        viewController?.setSort(sort)
    }

    func loadMore() {
        viewController?.loadMore()
    }

    /// Asks for the page above the window (the rows before `firstLoadedPosition`).
    func loadMoreBefore() {
        viewController?.loadMoreBefore()
    }

    /**
     * Jumps the window to `rank`: the controller clears its rows and lands the
     * page holding that rank, in the current sort. From the indicator's thumb.
     */
    func seekToRank(_ rank: Int64) {
        viewController?.seek(toRank: Int(rank))
    }

    /// Reloads the window from rank 1 (the tab reset after a seek).
    func reloadFromTop() {
        viewController?.reloadFromTop()
    }

    /// The drag label for `rank` over the current population, from the sdk.
    func scrollLabel(rank: Int64) -> PointsLeaderboardScrollLabel? {
        guard let parts = viewController?.getScrollLabel(rank) else {
            return nil
        }
        return PointsLeaderboardScrollLabel(parts)
    }

    func refresh() {
        viewController?.refresh()
    }

    /// Retries after an error: the controller re-requests the same page.
    func retry() {
        if rows.isEmpty {
            refresh()
        } else {
            loadMore()
        }
    }

    /// Flips the opt-in through the controller, which refuses a second change
    /// while one is out. `onChanged` runs once the server took the new
    /// setting, so another board showing the name (the Protocol tab) can
    /// reload; a failure is the alert's (`actionError`).
    func togglePointsPublic(onChanged: (() -> Void)? = nil) {
        guard let viewController else {
            actionError = sidecarText("something_went_wrong")
            return
        }
        viewController.setPublic(!isPointsPublic, callback: SetPointsPublicCallback { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    self?.actionError = error
                } else {
                    onChanged?()
                }
            }
        })
    }

    /**
     * Stores the tag (already normalized by `SdkValidateEmojiTag`), or an
     * empty string to clear it, through the controller, which refuses a second
     * save while one is out. `onDone` gets nil once stored, or the server's
     * message on failure.
     */
    func saveEmojiTag(_ tag: String, onDone: @escaping (String?) -> Void) {
        guard let viewController else {
            onDone(sidecarText("something_went_wrong"))
            return
        }
        viewController.setEmojiTag(tag, callback: SetEmojiTagCallback { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    onDone(nil)
                case .failure(let error):
                    onDone(error.text)
                }
            }
        })
    }
}
