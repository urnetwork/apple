//
//  NameAddressesView.swift
//  URnetwork
//
//  Addresses to change (DESIGN-UI N4; sdk, sidecar_name_addresses_view_controller.go):
//  the saved logins that use an address under a name which goes, each to be
//  changed at its own site. It reads the passwords' list, so it is there only
//  where the Sidecar runs.
//

import SwiftUI
import URnetworkSdk

struct NameAddressesScreen: SidecarScreenValue {
    struct Use: Identifiable, Equatable {
        let id: String
        var address = ""
        /// "" for one whose site isn't known
        var site = ""
        /// nil where there is no page to open
        var page: URL?
        /// the first of its site, which has the heading over it
        var startsGroup = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var totalCount: Int64 = 0
    var matchCount: Int64 = 0
    /// an SdkSidecarNameSize*
    var sizeId = SdkSidecarNameSizeSmall
    var uses: [Use] = []
    var hasMore = false

    var isLarge: Bool { sizeId == SdkSidecarNameSizeLarge }

    /// The uses under each site, in the order given; one group without a
    /// heading where the list is short.
    var groups: [(site: String, uses: [Use])] {
        guard sizeId != SdkSidecarNameSizeSmall else { return uses.isEmpty ? [] : [("", uses)] }
        return uses.reduce(into: []) { groups, use in
            if use.startsGroup || groups.isEmpty {
                groups.append((use.site, []))
            }
            groups[groups.count - 1].uses.append(use)
        }
    }
}

final class NameAddressesController: SidecarScreenController {
    private let addresses: SdkSidecarNameAddressesViewController

    init?(_ source: SidecarSource, host: String) {
        guard let addresses = source.sidecar.openNameAddressesViewController(source.api, host: host) else { return nil }
        self.addresses = addresses
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = addresses.add(NameAddressesChanges(changed))
        return { sub?.close() }
    }

    func start() { addresses.start() }
    func stop() { addresses.stop() }
    func close() { addresses.close() }

    func read(after held: NameAddressesScreen?) -> NameAddressesScreen? {
        sidecarRead(after: held, from: NameAddressesScreen(), since: addresses.getSnapshotSince) { next, snapshot in
            next = NameAddressesScreen(
                version: snapshot.version, shown: KitShown(snapshot.read), totalCount: snapshot.total,
                matchCount: snapshot.matchCount, sizeId: snapshot.sizeId,
                uses: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                    .init(
                        id: $0.key, address: $0.address, site: $0.site, page: NameWords.page($0.openUrl),
                        startsGroup: $0.startsGroup
                    )
                },
                hasMore: snapshot.hasMore
            )
            return true
        }
    }

    func refresh() { addresses.refresh() }
    func search(_ text: String) { addresses.setQuery(text) }
    func loadMore() { addresses.loadMore() }
}

/// The controller's listener, on an sdk thread.
private final class NameAddressesChanges: NSObject, SdkSidecarNameAddressesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func nameAddressesChanged() {
        changed()
    }
}

struct NameAddressesView: View {
    let host: String

    var body: some View {
        SidecarScreen(pageId: host, open: { NameAddressesController($0, host: host) }) { screen, controller in
            NameAddressesPage(screen: screen ?? NameAddressesScreen(), controller: controller)
        }
        .id(host)
    }
}

private struct NameAddressesPage: View {
    @Environment(\.openURL) private var openURL

    let screen: NameAddressesScreen
    let controller: NameAddressesController?

    @State private var query = ""

    var body: some View {
        let failed = String(localized: "Couldn't load. Check your connection and try again.")
        KitScreen(title: sidecarText("name_addresses")) {
            KitPageNote(sidecarText("name_addresses_line"))
            if screen.isLarge {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("name_addresses_search"))
                }
                KitPageNote(sidecarText("name_addresses_count", screen.totalCount.formatted()))
            }
            KitRead(
                shown: screen.shown, words: .page(empty: sidecarText("name_addresses_none"), failed: failed),
                skeletonCount: 4, onRetry: { controller?.refresh() }
            ) {
                if screen.uses.isEmpty {
                    KitPageNote(sidecarText("repo_access_no_match"))
                }
                ForEach(screen.groups, id: \.uses.first?.id) { group in
                    KitSection(title: group.site.isEmpty ? nil : sidecarAddress(group.site)) {
                        KitRows(rows: group.uses, content: row)
                    }
                }
                if screen.hasMore {
                    KitButton(
                        action: KitAction(label: sidecarText("bot_run_show_more")) { controller?.loadMore() },
                        weight: .text
                    )
                    .onAppear { controller?.loadMore() }
                }
            }
        }
        .privacySensitive()
        .kitOnChange(of: query) { controller?.search($0) }
    }

    private func row(_ use: NameAddressesScreen.Use) -> some View {
        KitRow(
            title: sidecarAddress(use.address), supporting: use.site.isEmpty ? nil : sidecarAddress(use.site),
            end: use.page == nil ? .none : .go(), titleLines: 2, action: use.page.map { page in { openURL(page) } }
        )
    }
}

/// The way there from the page Name, for one host. Nothing where no Sidecar
/// runs, whose saved logins it reads.
struct NameAddressesRow: View {
    @EnvironmentObject private var sidecarHost: SidecarHost

    let host: String
    let open: (NamesRoute) -> Void

    var body: some View {
        if !host.isEmpty, sidecarHost.source != nil {
            KitRow(title: sidecarText("name_addresses"), end: .go()) { open(.addresses(host: host)) }
        }
    }
}
