//
//  SearchController.swift
//  URnetwork
//
//  The search of mail and categories as plain values (DESIGN-UI B5; sdk,
//  sidecar_mail_search_view_controller.go).
//

import Foundation
import URnetworkSdk

struct SearchScreen: SidecarScreenValue {
    /// A place to keep the search to: an inbox, a group or a category.
    struct Scope: SidecarRow {
        let id: String
        let version: Int64
        let address: String
        let groupRepoId: String
        let category: String
        let name: String

        init(_ scope: SdkSidecarMailSearchScope) {
            id = scope.key
            version = scope.version
            address = scope.address
            groupRepoId = scope.groupRepoId
            category = scope.category
            name = scope.name
        }
    }

    /// No word of a message is in a crash report.
    struct Match: SidecarRow, CustomStringConvertible, CustomReflectable {
        let id: String
        let version: Int64
        let messageId: String
        let senderName: String
        let senderAddress: String
        let senderInitial: String
        let senderColor: Int
        let subject: String
        let snippet: String
        let date: Date?
        let inboxName: String
        /// an SdkSidecarSearchHit* value
        let state: String
        /// near: the word it has in place of the one typed
        let correction: String
        let by: String

        var description: String { "SearchScreen.Match" }
        var customMirror: Mirror { Mirror(self, children: [:]) }

        init(_ match: SdkSidecarMailMatch) {
            id = match.key
            version = match.version
            messageId = match.messageId
            senderName = match.senderName
            senderAddress = match.senderAddress
            senderInitial = match.senderInitial
            senderColor = match.senderColor
            subject = match.subject
            snippet = match.snippet
            date = sidecarDate(millis: match.timeMillis)
            inboxName = match.inboxName
            state = match.state
            correction = match.correction
            by = match.by
        }
    }

    /// Older mail that waits on a metered network: the person allows this very
    /// download.
    struct Download: Equatable {
        let number: Int64
        let byteCount: Int64
    }

    /// Another person's device would search older mail, once the person allowed
    /// it.
    struct Notice {
        let number: Int64
        let device: String
        let member: String
        let inbox: String
        let canAllow: Bool
        let task: BurnerTask
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// what the matches are of
    var text = ""
    /// there is something typed
    var hasText = false
    /// where, "" for everywhere
    var scopeName = ""
    /// an SdkSidecarMailSearch* time
    var time = ""
    var scopes = SidecarRows<Scope>()
    var categories: [Scope] = []
    var matches = SidecarRows<Match>()
    var canLoadMore = false
    /// the matches are in the order of their inboxes
    var isGrouped = false
    var isSearching = false
    var isDone = false
    var isOlder = false
    var canSearchOlder = false
    /// none here is not "no matches"
    var isLimited = false
    var isGroupUnavailable = false
    /// "", offline or update
    var waiting = ""
    var download: Download?
    /// an SdkSidecarSearchRemoteState* value, "" for none
    var remote = ""
    var isIndexerOffline = false
    var offlineIndexerName = ""
    var unmatchedBy: [String] = []
    var notice: Notice?
    var errorId = ""

    /// There is nothing, and nothing that may still be.
    var isNothing: Bool {
        isDone && matches.rows.isEmpty && categories.isEmpty && errorId.isEmpty && waiting.isEmpty
            && download == nil && !isLimited
    }
}

final class SearchController: SidecarScreenController {
    private let search: SdkSidecarMailSearchViewController

    /// The place it was opened from, until the person widens it.
    init?(_ source: SidecarSource, address: String, category: String, groupRepoId: String) {
        guard let search = source.sidecar.openMailSearchViewController(source.api) else { return nil }
        self.search = search
        search.setScope(address, groupRepoId: groupRepoId, category: category)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = search.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { search.start() }
    func stop() { search.stop() }

    func close() {
        // what was typed is gone once the person leaves
        search.clear()
        search.close()
    }

    func read(after held: SearchScreen?) -> SearchScreen? {
        guard let snapshot = search.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? SearchScreen(), snapshot) { return next }
        return search.getSnapshotSince(0).flatMap { Self.next(SearchScreen(), $0) }
    }

    private static func next(_ held: SearchScreen, _ snapshot: SdkSidecarMailSearchSnapshot) -> SearchScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.text = snapshot.text
        next.hasText = !snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        next.scopeName = snapshot.scopeName
        next.time = snapshot.time
        next.categories = burnerValues(snapshot.categories?.len()) {
            snapshot.categories?.get($0).map(SearchScreen.Scope.init)
        }
        next.canLoadMore = snapshot.canLoadMore
        next.isGrouped = snapshot.grouped
        next.isSearching = snapshot.searching
        next.isDone = snapshot.done
        next.isOlder = snapshot.older
        next.canSearchOlder = snapshot.canSearchOlder
        next.isLimited = snapshot.limited
        next.isGroupUnavailable = snapshot.groupUnavailable
        next.waiting = snapshot.waiting
        next.download = snapshot.download.map { .init(number: $0.number, byteCount: $0.byteCount) }
        next.remote = snapshot.remote
        next.isIndexerOffline = snapshot.indexerOffline
        next.offlineIndexerName = snapshot.indexerOfflineName
        next.unmatchedBy = burnerValues(snapshot.unmatchedBy?.len()) { snapshot.unmatchedBy?.get($0) }
        next.notice = snapshot.notice.map {
            .init(
                number: $0.number,
                device: $0.device,
                member: $0.member,
                inbox: $0.inbox,
                canAllow: $0.canAllow,
                task: BurnerTask($0.task)
            )
        }
        next.errorId = snapshot.errorId
        let fits = next.scopes.apply(snapshot.scopeList) { snapshot.scopes?.get($0).map(SearchScreen.Scope.init) }
            && next.matches.apply(snapshot.list) { snapshot.matches?.get($0).map(SearchScreen.Match.init) }
        return fits ? next : nil
    }

    // MARK: what the person does. Each returns at once

    func retry() { search.refresh() }
    func setText(_ text: String) { search.setText(text) }
    /// nil for everywhere.
    func setScope(_ scope: SearchScreen.Scope?) {
        search.setScope(
            scope?.address ?? "",
            groupRepoId: scope?.groupRepoId ?? "",
            category: scope?.category ?? ""
        )
    }
    func setTime(_ time: String) { search.setTime(time) }
    func searchOlder() { search.searchOlder() }
    func allow(_ download: SearchScreen.Download) { search.allowDownload(download.number, byteCount: download.byteCount) }
    func loadMore() { search.loadMore() }
    func answerNotice(_ number: Int64, _ isAllowed: Bool) { search.answerNotice(number, allow: isAllowed) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailSearchListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailSearchChanged() { changed() }
}
