//
//  NetworkSharesController.swift
//  URnetwork
//
//  What this network shares with others and what others share with it, as plain
//  values (sdk, sidecar_network_shares.go). A network's name and a target's are
//  other people's words, and are only ever text.
//

import Foundation
import URnetworkSdk

struct NetworkSharesScreen: SidecarScreenValue {
    /// A device, a service or a subnet.
    struct Target: Identifiable, Equatable {
        let id: String
        let name: String
        let deviceName: String
        /// an SdkSidecarNetworkShareKind* value
        let kindId: String
        /// what the giver has it under, "" where it isn't known here
        let address: String
        let protocolName: String
        let ports: String
        /// where this network's devices reach it, "" for one given
        let hereAddress: String
        let isGone: Bool
        /// picked, in a draft
        let isOn: Bool
    }

    struct Share: Identifiable, Equatable {
        let id: String
        let version: Int64
        /// SdkSidecarNetworkShareSide*, State* and Reason* values
        let sideId: String
        let stateId: String
        let reasonId: String
        /// what the server says it is called, "" while nobody took it, or where
        /// it isn't known; the id stands beside it
        let networkName: String
        let networkId: String
        let targets: [Target]
        /// nil while it isn't on
        let endsAt: Date?
        let inviteEndsAt: Date?
        /// what both people compare, "" while nobody accepted
        let checkNumber: String
        /// the device that keeps one that was taken going, and when it pauses
        /// without that one
        let keyDeviceName: String
        let dueAt: Date?
        /// SdkSidecarNetworkShareAct* values, in order
        let actIds: [String]
        let isActing: Bool
        /// where it was ended here: the device that holds the network's storage
        /// and hasn't heard of it, "" where its name isn't known
        var storageDeviceName = ""

        var isTaken: Bool { sideId == SdkSidecarNetworkShareSideTaken }
    }

    struct Draft: Equatable {
        let revision: Int64
        /// what can be shared is still read
        let isReading: Bool
        let candidates: [Target]
        let isLarge: Bool
        let query: String
        let pickedCount: Int
        let canMake: Bool
        let isMaking: Bool
    }

    /// The code is shown this once.
    struct Invite: Equatable, CustomStringConvertible, CustomReflectable {
        let code: String
        let endsAt: Date?
        let targets: [Target]

        var description: String { "NetworkSharesScreen.Invite" }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    /// What a code offers.
    struct Look: Equatable {
        let revision: Int64
        /// an SdkSidecarNetworkShareLook* value
        let stateId: String
        let networkName: String
        let networkId: String
        let targets: [Target]
        let endsAt: Date?
        let isAccepting: Bool
    }

    /// The question before an act.
    struct Review: Equatable {
        let revision: Int64
        let actId: String
        let share: Share
        /// SdkSidecarNetworkShareLifetime* values, for turning on alone
        let lifetimeIds: [String]
        let lifetimeId: String
        /// what it is about is still read
        let isReading: Bool
        /// an SdkSidecarNetworkShareServersLearn* value, "" for nothing new
        var serversLearnId = ""
    }

    struct Notice: Equatable {
        /// an SdkSidecarNetworkShareOutcome* value
        let outcomeId: String
        /// what it was about, nil for a code, which has no share yet
        var shareId: String?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var mayShare = false
    /// an SdkSidecarNetworkSharesBlocked* value, "" for none
    var blockedId = ""
    var given: [Share] = []
    var taken: [Share] = []
    var isCut = false
    var selected: Share?
    /// the one that was open isn't there any more
    var isSelectedGone = false
    /// at most one of these four
    var draft: Draft?
    var invite: Invite?
    var look: Look?
    var review: Review?
    /// the share whose act waits for an approval, nil for none
    var waitingId: String?
    var notice: Notice?

    /// What a share's page says of the last act and of one that waits: only what
    /// is about that share.
    func about(_ share: Share) -> NetworkSharesScreen {
        only { $0 == share.id }
    }

    /// What the list says: all of it, but for what the open share's page has.
    var aboutOthers: NetworkSharesScreen {
        guard let selected else { return self }
        return only { $0 != selected.id }
    }

    private func only(_ isMeant: (String?) -> Bool) -> NetworkSharesScreen {
        var next = self
        next.waitingId = waitingId.flatMap { isMeant($0) ? $0 : nil }
        next.notice = notice.flatMap { isMeant($0.shareId) ? $0 : nil }
        return next
    }

    /// Why the press in the sheet of a code came to nothing. One that has a share
    /// is of an act before it.
    var codeNotice: Notice? { notice.flatMap { $0.shareId == nil ? $0 : nil } }

    var holdsOnceGiven: Bool { invite != nil }
}

final class NetworkSharesController: SidecarScreenController {
    private let shares: SdkSidecarNetworkSharesViewController
    /// what a new share begins with, a row of Bridge's; asked for once
    private var targetKey: String

    init?(_ source: SidecarSource, targetKey: String) {
        guard let shares = source.sidecar.openNetworkSharesViewController(source.api) else { return nil }
        self.shares = shares
        self.targetKey = targetKey
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = shares.add(NetworkSharesChanges(changed))
        return { sub?.close() }
    }

    func start() {
        shares.start()
        if !targetKey.isEmpty {
            shares.startShare(of: targetKey)
            targetKey = ""
        }
    }
    func stop() { shares.stop() }
    func close() { shares.close() }

    func read(after held: NetworkSharesScreen?) -> NetworkSharesScreen? {
        guard let snapshot = shares.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = NetworkSharesScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.mayShare = snapshot.mayShare
        next.blockedId = snapshot.blockedId
        next.given = Self.shares(snapshot.given)
        next.taken = Self.shares(snapshot.taken)
        next.isCut = snapshot.isCut
        next.selected = snapshot.selected.map(Self.share)
        next.isSelectedGone = snapshot.selectedGone
        next.draft = snapshot.draft.map {
            .init(
                revision: $0.revision, isReading: $0.isReading, candidates: Self.targets($0.candidates),
                isLarge: $0.sizeId == SdkSidecarSizeLarge, query: $0.query, pickedCount: Int($0.pickedCount),
                canMake: $0.canMake, isMaking: $0.isMaking
            )
        }
        next.invite = snapshot.invite.map {
            .init(code: $0.code, endsAt: sidecarDate(millis: $0.endsAtMillis), targets: Self.targets($0.targets))
        }
        next.look = snapshot.look.map {
            .init(
                revision: $0.revision, stateId: $0.stateId, networkName: $0.networkName, networkId: $0.networkId,
                targets: Self.targets($0.targets), endsAt: sidecarDate(millis: $0.endsAtMillis),
                isAccepting: $0.isAccepting
            )
        }
        next.review = snapshot.review.flatMap { review in
            review.share.map { share in
                .init(
                    revision: review.revision, actId: review.actId, share: Self.share(share),
                    lifetimeIds: burnerValues(review.lifetimes?.len()) { review.lifetimes?.get($0) },
                    lifetimeId: review.lifetimeId, isReading: review.isReading,
                    serversLearnId: review.serversLearnId
                )
            }
        }
        next.waitingId = snapshot.waiting?.key
        next.notice = snapshot.notice.map {
            .init(outcomeId: $0.outcomeId, shareId: $0.share?.key)
        }
        return next
    }

    private static func shares(_ list: SdkSidecarNetworkShareList?) -> [NetworkSharesScreen.Share] {
        burnerValues(list?.len()) { list?.get($0).map(share) }
    }

    private static func share(_ share: SdkSidecarNetworkShare) -> NetworkSharesScreen.Share {
        .init(
            id: share.key, version: share.version, sideId: share.sideId, stateId: share.stateId,
            reasonId: share.reasonId, networkName: share.networkName, networkId: share.networkId,
            targets: targets(share.targets),
            endsAt: sidecarDate(millis: share.endsAtMillis), inviteEndsAt: sidecarDate(millis: share.inviteEndsAtMillis),
            checkNumber: share.checkNumber, keyDeviceName: share.keyDeviceName,
            dueAt: sidecarDate(millis: share.dueAtMillis),
            actIds: burnerValues(share.actIds?.len()) { share.actIds?.get($0) }, isActing: share.isActing,
            storageDeviceName: share.storageDeviceName
        )
    }

    private static func targets(_ list: SdkSidecarNetworkShareTargetList?) -> [NetworkSharesScreen.Target] {
        burnerValues(list?.len()) { index in
            list?.get(index).map {
                .init(
                    id: $0.key, name: $0.name, deviceName: $0.deviceName, kindId: $0.kindId, address: $0.address,
                    protocolName: $0.protocol, ports: $0.ports, hereAddress: $0.hereAddress, isGone: $0.isGone,
                    isOn: $0.isOn
                )
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { shares.refresh() }
    func select(_ share: NetworkSharesScreen.Share?) { shares.select(share?.id ?? "") }
    func dismissNotice() { shares.dismissNotice() }

    func startShare() { shares.startShare() }
    func set(_ target: NetworkSharesScreen.Target, isOn: Bool) { shares.setTarget(target.id, on: isOn) }
    func search(_ query: String) { shares.setTargetQuery(query) }
    func cancelShare() { shares.cancelShare() }
    func makeInvite(_ draft: NetworkSharesScreen.Draft) { shares.makeInvite(draft.revision) }
    func closeInvite() { shares.closeInvite() }

    /// Claims nothing, and the other network isn't told.
    func look(_ code: String) { shares.look(code) }
    func cancelLook() { shares.cancelLook() }
    /// Yes to what `look` shows, and to nothing newer.
    func accept(_ look: NetworkSharesScreen.Look) { shares.accept(look.revision) }

    /// Only opens the question.
    func ask(_ actId: String, of share: NetworkSharesScreen.Share) { shares.ask(share.id, actId: actId) }
    func setLifetime(_ id: String) { shares.setLifetime(id) }
    func confirm(_ review: NetworkSharesScreen.Review) { shares.confirm(review.revision) }
    func cancelReview() { shares.cancelReview() }
}

/// On an sdk thread.
private final class NetworkSharesChanges: NSObject, SdkSidecarNetworkSharesListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func networkSharesChanged() { changed() }
}
