//
//  GoAppsView.swift
//  URnetwork
//
//  The second group of the Programs page (DESIGN-UI T13): the person's Go apps
//  under a heading of their own. A Go app has no agents, so its row has
//  nothing of a program's.
//

import SwiftUI
import URnetworkSdk

/// Go apps alone, for a person whose programs fill the page above them.
struct GoAppsView: View {
    let onOpen: (_ key: String) -> Void

    var body: some View {
        SidecarScreen(open: GoAppsController.init) { screen, controller in
            KitScreen(title: sidecarText("go_apps_title")) {
                if let screen, screen.isShown {
                    GoAppsGroup(screen: screen, controller: controller, isTitled: false, onOpen: onOpen)
                } else {
                    KitSection {
                        KitRead(
                            shown: screen?.shown ?? .loading, words: GoAppsGroup.words, skeletonCount: 5,
                            onRetry: { controller?.refresh() }
                        ) {}
                    }
                }
            }
        }
    }
}

/// The group. Put it in a KitColumn, as KitRows.
struct GoAppsGroup: View {
    static var words: KitReadWords {
        .page(empty: sidecarText("go_apps_failed"), failed: sidecarText("go_apps_failed"))
    }

    @State private var query = ""

    let screen: GoAppsScreen
    let controller: GoAppsController?
    var isTitled = true
    let onOpen: (_ key: String) -> Void

    private var isRead: Bool { screen.shown.body == .content }
    private var foundNone: Bool { isRead && screen.foundCount == 0 && 0 < screen.count }
    private var hasHead: Bool { screen.canSearch || !isRead || screen.shown.stale != .none || foundNone }

    var body: some View {
        KitSection(title: isTitled ? sidecarText("go_apps_title") : nil) {
            if hasHead {
                head
                    .padding(.bottom, KitSpace.m)
            }
            if isRead, screen.groups.isEmpty {
                KitRows(rows: screen.rows.rows, content: row)
            }
        }
        if isRead, !screen.groups.isEmpty {
            KitFolds(
                groups: screen.groups.map { group in
                    KitFoldGroup(
                        id: group.id, title: GoAppWords.group(group.id),
                        rows: screen.rows.rows.filter { $0.groupId == group.id }, isUrgent: group.isUrgent
                    )
                },
                totalCount: screen.count,
                content: row
            )
        }
        if isRead {
            BurnerMore(
                edges: screen.rows.edges, count: screen.rows.rows.count, failed: sidecarText("go_apps_failed")
            ) { controller?.loadOlder() }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if screen.canSearch {
                KitSearch(text: $query, label: sidecarText("go_apps_search"))
                    .onChange(of: query) { controller?.setSearch($0) }
                    .task(id: controller.map(ObjectIdentifier.init)) {
                        // another controller begins without what was looked for
                        if !query.isEmpty {
                            controller?.setSearch(query)
                        }
                    }
            }
            KitRead(
                shown: screen.shown, words: Self.words, isInCard: true, onRetry: { controller?.refresh() }
            ) {
                if foundNone {
                    KitNote(text: sidecarText("go_apps_none_found", sidecarName(screen.search)))
                }
            }
        }
    }

    private func row(_ app: GoAppsScreen.Row) -> some View {
        KitRow(title: app.name, supporting: GoAppWords.row(app), end: GoAppWords.end(app)) { onOpen(app.id) }
    }
}

/// New Go app, from the menu of the Programs page (owner decision 1208): it
/// asks for a name, and opens the Go app once it is made. One that is made
/// after the person closed this only joins the list.
struct GoAppMaking: ViewModifier {
    @Binding var isAsking: Bool

    let screen: GoAppsScreen?
    let controller: GoAppsController?
    let onOpen: (_ key: String) -> Void

    func body(content: Content) -> some View {
        content
            .signedInSheet(isPresented: $isAsking) {
                GoAppNewSheet(make: screen?.make, onMake: { controller?.make($0) }, onClose: { isAsking = false })
            }
            .onChange(of: screen?.make) { settle($0, isAsking: isAsking) }
            .onChange(of: isAsking) { settle(screen?.make, isAsking: $0) }
    }

    private func settle(_ make: GoAppsScreen.Make?, isAsking: Bool) {
        guard let make, !make.isMaking else { return }
        if isAsking, !make.key.isEmpty {
            self.isAsking = false
            onOpen(make.key)
        }
        // an answer that nobody waits for isn't kept for the next time
        if !isAsking || !make.key.isEmpty {
            controller?.dismissMake()
        }
    }
}

struct GoAppNewSheet: View {
    @State private var name = ""

    let make: GoAppsScreen.Make?
    let onMake: (_ name: String) -> Void
    let onClose: () -> Void

    private var isMaking: Bool { make?.isMaking == true }

    var body: some View {
        // what went wrong with one name isn't said of the next
        let failed = Self.failed(make, typed: name)
        KitSheet(heading: sidecarText("go_app_new")) {
            KitPageNote(sidecarText("go_app_new_body"))
            BotFormField(
                label: String(localized: "Name"), value: name, kind: .name, note: failed.flatMap(GoAppWords.badName),
                isEnabled: !isMaking
            ) { name = $0 }
                .padding(.top, KitSpace.gap(.block))
            KitPageNote(failed.flatMap(GoAppWords.notMade))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: KitAction(
                    label: String(localized: "Create"), isEnabled: !Self.trimmed(name).isEmpty && !isMaking
                ) { onMake(name) },
                isBusy: isMaking
            )
        }
    }

    static func failed(_ make: GoAppsScreen.Make?, typed: String) -> GoAppsScreen.Make? {
        make.flatMap { !$0.errorId.isEmpty && $0.name == trimmed(typed) ? $0 : nil }
    }

    private static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}
