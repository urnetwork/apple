//
//  TuningView.swift
//  URnetwork
//
//  Settings › Models › Tuning: finds, for a model the person has, the settings
//  that solve more for less. The models by what pays for them, and one model's
//  page over the list or beside it.
//

import SwiftUI
import URnetworkSdk

struct TuningView: View {
    /// where support's notice is read
    let openSupport: () -> Void

    var body: some View {
        SidecarDetailScreen(
            open: TuningController.init,
            detailId: { _, model in model }
        ) { screen, controller, open in
            TuningList(screen: screen ?? TuningScreen(), controller: controller, open: open)
        } detail: { _, model, _ in
            if let model {
                ModelTuningView(model: model, openSupport: openSupport)
            }
        }
        .environment(\.sidecarPages, nil)
    }
}

private struct TuningList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @EnvironmentObject private var host: SidecarHost
    @State private var query = ""

    let screen: TuningScreen
    let controller: TuningController?
    let open: (_ model: String?) -> Void

    var body: some View {
        KitScreen(title: sidecarText("tuning_title")) {
            KitPageNote(screen.isRunHere ? sidecarText("tuning_line") : sidecarText("tuning_elsewhere"))
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("bot_run_models_empty"), failed: sidecarText("models_unread")),
                skeletonCount: 6,
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if screen.canSearch || !query.isEmpty {
                    KitSearch(text: $query, label: sidecarText("burner_search_title"))
                        .padding(.top, KitSpace.gap(.block))
                }
                if screen.isNoMatch {
                    KitSection {
                        KitMessage(text: sidecarText("picker_none"), isInCard: true)
                    }
                }
                ForEach(screen.groups, content: group)
                BurnerMore(
                    edges: screen.rows.edges, count: screen.rows.rows.count, failed: sidecarText("models_unread")
                ) { controller?.loadOlder() }
            }
        }
        .task(id: screen.isAnyRunning) {
            // one that ended with no page open is found out here
            if let isRunning = screen.isAnyRunning {
                host.setTuning(isRunning)
            }
        }
        .onChange(of: query) { controller?.search($0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            // another controller begins without what was looked for
            if !query.isEmpty {
                controller?.search(query)
            }
        }
    }

    /// Its rows that are here: the window may end before the group does.
    @ViewBuilder
    private func group(_ group: TuningScreen.Group) -> some View {
        let rows = screen.rows.rows.filter { $0.groupId == group.id }
        if !rows.isEmpty {
            KitSection(title: TuningWords.group(group)) {
                KitRows(rows: rows) { row in
                    KitRow(
                        title: row.name, supporting: TuningWords.row(row), end: TuningWords.end(row),
                        isSelected: row.id == besideId
                    ) { open(row.id) }
                }
            }
        }
    }
}
