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
            detailId: { _, key in key }
        ) { screen, controller, open in
            TuningList(screen: screen ?? TuningScreen(), controller: controller, open: open)
        } detail: { _, key, _ in
            if let place = key.flatMap(TuningPlace.init(key:)) {
                ModelTuningView(place: place, openSupport: openSupport)
            }
        }
        .environment(\.sidecarPages, nil)
    }
}

private struct TuningList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @EnvironmentObject private var host: SidecarHost
    @State private var query = ""
    /// whose tunings the person chose to see, "" for this device
    @State private var deviceId = ""
    @State private var isDeviceAsked = false

    let screen: TuningScreen
    let controller: TuningController?
    /// by a TuningPlace's key
    let open: (_ key: String?) -> Void

    /// Another controller begins with this device, and takes a computer once it
    /// has read of it.
    private struct DeviceAsk: Equatable {
        let controller: ObjectIdentifier?
        let deviceId: String
        let isKnown: Bool
    }

    private var deviceAsk: DeviceAsk {
        DeviceAsk(
            controller: controller.map(ObjectIdentifier.init), deviceId: deviceId,
            isKnown: deviceId.isEmpty || screen.devices.contains { $0.id == deviceId }
        )
    }

    private var away: String? { TuningWords.away(screen.shown.errorId, screen.device) }

    var body: some View {
        KitScreen(title: sidecarText("tuning_title")) {
            KitPageNote(screen.isRunHere ? sidecarText("tuning_line") : sidecarText("tuning_elsewhere"))
            if !screen.devices.isEmpty || screen.device != nil {
                KitSection {
                    KitGroup { runsOn }
                }
            }
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("bot_run_models_empty"), failed: away ?? sidecarText("models_unread"),
                    unavailable: away
                ),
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
        .task(id: deviceAsk) {
            if deviceAsk.isKnown {
                controller?.setDevice(deviceId)
            }
        }
        .sidecarSheet(isDeviceAsked ? screen : nil, id: { _ in "device" }, onClose: { isDeviceAsked = false }) {
            TuningDeviceSheet(screen: $0) { chosenId in
                isDeviceAsked = false
                if chosenId != deviceId {
                    // the open page is about the computer that was chosen before
                    open(nil)
                    deviceId = chosenId
                }
            }
        }
    }

    /// Whose tunings the page shows, and the way to another computer's.
    private var runsOn: some View {
        KitRow(
            title: sidecarText("bot_agent_runs_on"),
            supporting: screen.device.flatMap { $0.isAway ? TuningWords.standing($0) : nil },
            end: .go(screen.device.map(TuningWords.name) ?? sidecarText("bot_run_this_device")),
            isWhole: true
        ) { isDeviceAsked = true }
    }

    /// Its rows that are here: the window may end before the group does.
    @ViewBuilder
    private func group(_ group: TuningScreen.Group) -> some View {
        let rows = screen.rows.rows.filter { $0.groupId == group.id }
        if !rows.isEmpty {
            KitSection(title: TuningWords.group(group, on: screen.device)) {
                KitRows(rows: rows) { row in
                    let key = TuningPlace(deviceId: screen.device?.id ?? "", model: row.id).key
                    KitRow(
                        title: row.name, supporting: TuningWords.row(row, on: screen.device),
                        end: TuningWords.end(row), isSelected: key == besideId
                    ) { open(key) }
                }
            }
        }
    }
}

/// This device and the person's other computers, each with how it is. One that
/// this device may not open can't be chosen.
struct TuningDeviceSheet: View {
    let screen: TuningScreen
    let onPick: (_ deviceId: String) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bot_agent_runs_on")) {
            KitPageNote(BotHarnessWords.denied(screen.devicesDeniedById))
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("bot_run_this_device"), end: .choice(isChosen: screen.device == nil),
                        isWhole: true
                    ) { onPick("") }
                    ForEach(screen.devices) { device in
                        KitRow(
                            title: TuningWords.name(device),
                            supporting: TuningWords.standing(device),
                            end: .choice(isChosen: device.id == screen.device?.id),
                            isEnabled: Self.canPick(device, in: screen),
                            isWhole: true
                        ) { onPick(device.id) }
                    }
                }
            }
        } foot: {
            EmptyView()
        }
    }

    static func canPick(_ device: TuningDevice, in screen: TuningScreen) -> Bool {
        device.id == screen.device?.id || device.statusId != SdkSidecarHarnessDenied
    }
}
