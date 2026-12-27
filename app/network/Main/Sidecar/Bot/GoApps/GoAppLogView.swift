//
//  GoAppLogView.swift
//  URnetwork
//
//  What a Go app printed (DESIGN-UI T76): the newest line last, followed while
//  the person is at it. It is announced to no one: a screen reader reads it
//  where the person goes to it.
//

import SwiftUI
import URnetworkSdk

struct GoAppLogView: View {
    let key: String
    /// whose log it is, "" for this device's
    let deviceId: String
    let deviceName: String

    var body: some View {
        SidecarScreen(open: { GoAppLogController($0, key: key, deviceId: deviceId) }) { screen, controller in
            GoAppLogPage(screen: screen ?? GoAppLogScreen(), controller: controller, deviceName: deviceName)
        }
    }
}

private struct GoAppLogPage: View {
    @State private var query = ""

    let screen: GoAppLogScreen
    let controller: GoAppLogController?
    let deviceName: String

    var body: some View {
        KitWindowList(
            rows: screen.lines,
            newest: .last,
            failed: sidecarText("go_app_log_failed"),
            isOnCard: false,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) },
            content: { GoAppLogLine(line: $0) },
            head: {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    if screen.canSearch {
                        KitSearch(text: $query, label: sidecarText("go_app_log_search"))
                    }
                    if let asOf = GoAppWords.log(asOf: screen.asOf, deviceName: deviceName) {
                        KitNote(text: asOf)
                    }
                    KitRead(
                        shown: screen.shown, words: words, skeletonCount: 8, onRetry: { controller?.refresh() }
                    ) {}
                }
                .padding(.vertical, KitSpace.gap(.block))
            }
        )
        .kitPage(title: sidecarText("go_app_log"))
        .onChange(of: query) { controller?.setSearch($0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            // another controller begins without what was looked for
            if !query.isEmpty {
                controller?.setSearch(query)
            }
        }
    }

    private var words: KitReadWords {
        .page(
            empty: screen.search.isEmpty
                ? sidecarText("go_app_log_empty") : sidecarText("go_app_log_none_found", sidecarName(screen.search)),
            failed: sidecarText("go_app_log_failed"),
            unavailable: GoAppWords.noLog(screen.shown, deviceName: deviceName)
        )
    }
}

/// One line as it was printed. What this app says of the Go app stands in its
/// own type, so that nothing a Go app prints looks like it.
struct GoAppLogLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let line: GoAppLogScreen.Line

    var body: some View {
        if line.isOurs {
            KitNote(text: line.text)
        } else {
            Text(verbatim: line.text)
                .font(themeManager.currentTheme.kitCodeFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .textSelection(.enabled)
                .padding(.horizontal, KitSpace.edge)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// The last lines, on the Go app's own page, or what stands in their place.
struct GoAppLogTail: View {
    let screen: GoAppLogScreen?
    let deviceName: String

    var body: some View {
        let lines = screen?.tail ?? []
        if !lines.isEmpty {
            if let asOf = GoAppWords.log(asOf: screen?.asOf, deviceName: deviceName) {
                KitNote(text: asOf)
                    .padding(.bottom, KitSpace.s)
            }
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { GoAppLogLine(line: $0) }
                }
                .padding(.vertical, KitSpace.m)
            }
        } else {
            switch screen?.shown.body ?? .skeleton {
            case .skeleton: KitSkeleton(count: 3, hasSupporting: false)
            case .content, .empty: KitNote(text: sidecarText("go_app_log_empty"))
            case .failed: KitNote(text: sidecarText("go_app_log_failed"))
            default: KitNote(text: GoAppWords.noLog(screen?.shown ?? .loading, deviceName: deviceName))
            }
        }
    }
}
