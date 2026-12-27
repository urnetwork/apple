//
//  GoAppView.swift
//  URnetwork
//
//  One Go app (DESIGN-UI T76): what waits for the person first, then where it
//  runs, what it publishes, what it printed, what it may do, and its source.
//

import SwiftUI
import URnetworkSdk

/// Where the pages of Go apps lead beyond themselves.
struct GoAppLinks {
    var open: (BotRoute) -> Void = { _ in }
    /// where the request of a publish is approved
    var approvals: () -> Void = {}
    var moveStorage: () -> Void = {}

    /// A file of the source over the page, at a line from 1, 0 for none. Back
    /// returns to the same place of the page.
    func edit(_ address: String, line: Int = 0) {
        open(.file(FileEditorTarget(words: address, agentId: "", line: line)))
    }
}

struct GoAppView: View {
    private struct LogOf: Hashable {
        let controllerId: ObjectIdentifier?
        let deviceId: String
    }

    /// a row's, a folder or a file in it
    let key: String
    let links: GoAppLinks

    @StateObject private var log: BotHolder<GoAppLogController>

    init(key: String, links: GoAppLinks) {
        self.key = key
        self.links = links
        _log = StateObject(wrappedValue: BotHolder { GoAppLogController($0, key: key) })
    }

    var body: some View {
        SidecarScreen(open: { GoAppController($0, key: key) }) { screen, controller in
            GoAppPage(key: key, screen: screen, log: log.screen, controller: controller, links: links)
                // the log is of the device that the page shows
                .task(id: LogOf(
                    controllerId: log.screen == nil ? nil : log.controller.map(ObjectIdentifier.init),
                    deviceId: screen?.logDeviceId ?? ""
                )) {
                    if let deviceId = screen?.logDeviceId {
                        log.controller?.setDevice(deviceId)
                    }
                }
        }
        .modifier(BotPlaceFollowing { host, isShown, _ in
            log.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
    }
}

private struct GoAppPage: View {
    @State private var asked: KitConfirmation?
    /// the question whose sheet is open, "" for none
    @State private var publishingId = ""
    @State private var isBudgeting = false

    let key: String
    let screen: GoAppScreen?
    let log: GoAppLogScreen?
    let controller: GoAppController?
    let links: GoAppLinks

    private var shown: KitShown { screen?.shown ?? .loading }
    private var isRead: Bool { shown.body == .content }

    var body: some View {
        let state = screen.map(spoken) ?? ""
        KitScreen(title: title, menu: menu) {
            GoAppRead(shown: shown) { controller?.refresh() }
            if let screen, isRead {
                GoAppProblem(problem: screen.problem)
                asks(screen)
                now(screen)
                addresses(screen)
                if screen.file?.hasHole == true {
                    KitSection {
                        GoAppHole(screen: screen, controller: controller)
                    }
                }
                logTail(screen)
                may(screen)
                source(screen)
                did(screen)
            }
        }
        .kitFoot(isShown: isRead && hasFoot) {
            if let screen {
                foot(screen)
            }
        }
        .kitConfirmation($asked)
        .modifier(GoAppSheets(
            screen: isRead ? screen : nil, controller: controller, links: links, publishingId: $publishingId,
            isBudgeting: $isBudgeting
        ))
        // a change of how it goes is said, and never its log
        .onChange(of: state) { [state] next in
            if !state.isEmpty, !next.isEmpty {
                KitAnnouncement.say(next)
            }
        }
    }

    private var title: String {
        guard let name = screen?.name, !name.isEmpty else { return sidecarText("go_apps_title") }
        return name
    }

    private var menu: [KitAction] {
        // the first build is the page's button, and what it finds is at Source
        guard let screen, isRead, screen.canBuild, screen.file != nil, screen.primaryId != SdkSidecarGoAppDoBuild else {
            return []
        }
        return [KitAction(label: sidecarText("go_app_build_again")) { controller?.build() }]
    }

    private func spoken(_ screen: GoAppScreen) -> String {
        let runs = screen.runs.map { "\(GoAppWords.device($0)), \(GoAppWords.state($0))" }
        return (runs.isEmpty ? [GoAppWords.state(screen.stateId)] : runs).joined(separator: "\n")
    }

    // MARK: the page's one button

    private var hasFoot: Bool {
        [SdkSidecarGoAppDoStop, SdkSidecarGoAppDoRun, SdkSidecarGoAppDoBuild].contains(screen?.primaryId ?? "")
            || screen.flatMap(whyNotBuilt) != nil
    }

    /// Why there is no Build where it would be the page's button.
    private func whyNotBuilt(_ screen: GoAppScreen) -> String? {
        screen.primaryId.isEmpty && screen.questions.isEmpty && !screen.build.isOut && !screen.hasNoSource
            ? GoAppWords.cannotBuild(screen) : nil
    }

    @ViewBuilder
    private func foot(_ screen: GoAppScreen) -> some View {
        switch screen.primaryId {
        case SdkSidecarGoAppDoStop:
            // it asks nothing first, and stops it on every device
            KitButton(
                action: KitAction(label: sidecarText("bot_run_stop"), isDanger: true, isEnabled: screen.canStop) {
                    controller?.stop(deviceId: "")
                },
                isFullWidth: true, isBusy: screen.isStopping
            )
        case SdkSidecarGoAppDoRun: GoAppRunButton(screen: screen, controller: controller)
        case SdkSidecarGoAppDoBuild: GoAppBuildButton(screen: screen, controller: controller)
        default:
            if let why = whyNotBuilt(screen) {
                KitNote(text: why)
            }
        }
    }

    // MARK: what waits for the person

    @ViewBuilder
    private func asks(_ screen: GoAppScreen) -> some View {
        ForEach(screen.questions) { question in
            KitSection {
                GoAppQuestionCard(screen: screen, question: question, controller: controller, links: links) {
                    publishingId = question.id
                }
            }
        }
        ForEach(screen.runs.filter(\.isIdle)) { run in
            KitSection {
                KitAttention(
                    title: sidecarText("go_app_still_needed"),
                    message: run.isHere
                        ? sidecarText("go_app_still_needed_body")
                        : sidecarText("go_app_still_needed_on", sidecarName(run.deviceName)),
                    actions: [
                        KitAction(label: sidecarText("go_app_keep_running"), isEnabled: !screen.isMaking) {
                            controller?.keepRunning(deviceId: run.id)
                        },
                        KitAction(label: sidecarText("bot_run_stop"), isDanger: true, isEnabled: screen.canStop) {
                            controller?.stop(deviceId: run.id)
                        },
                    ]
                )
            }
        }
    }

    // MARK: where it runs, this device first

    @ViewBuilder
    private func now(_ screen: GoAppScreen) -> some View {
        let isOneOfSeveral = 1 < screen.runs.filter(\.canStop).count
        KitSection {
            KitGroup {
                if screen.runs.isEmpty {
                    KitRow(title: GoAppWords.state(screen.stateId))
                }
                ForEach(screen.runs) { run($0, isOneOfSeveral: isOneOfSeveral, canStop: screen.canStop) }
                if screen.build.isOut {
                    GoAppBuildLine(build: screen.build)
                }
                if screen.canRunOn {
                    KitRow(title: GoAppWords.runOn(runsHere: screen.runsHere), end: .go()) {
                        controller?.openPlaces(true)
                    }
                }
            }
        }
        ForEach(screen.runs.filter(\.isSlow)) { KitPageNote(GoAppWords.slow($0)) }
        if !screen.agentName.isEmpty {
            KitPageNote(sidecarText("go_app_built_by", sidecarName(screen.agentName)))
        }
        if !screen.goesOnNames.isEmpty {
            let names = GoAppWords.names(screen.goesOnNames.map(sidecarName))
            KitPageNote(sidecarText("go_app_goes_on", names))
            if screen.isDataHere {
                KitPageNote(sidecarText("go_app_data_here", names))
            }
        }
    }

    private func run(_ run: GoAppScreen.Run, isOneOfSeveral: Bool, canStop: Bool) -> some View {
        let state = GoAppWords.state(run)
        let stops = isOneOfSeveral && run.canStop
        return KitRow(
            title: GoAppWords.device(run),
            supporting: KitRules.facts([
                stops ? state : nil,
                run.isEnclave ? sidecarText("programs_place_enclave") : nil,
                GoAppWords.seen(run.seenAt) ?? run.since.map { sidecarWhen($0) },
                run.errorText,
            ]),
            end: stops
                ? .act(KitAction(label: sidecarText("bot_run_stop"), isDanger: true, isEnabled: canStop) {
                    controller?.stop(deviceId: run.id)
                })
                : .status(GoAppWords.dot(run.stateId, isAway: run.seenAt != nil), state)
        )
    }

    // MARK: what it publishes

    /// Each address whole, with who may open it.
    @ViewBuilder
    private func addresses(_ screen: GoAppScreen) -> some View {
        if !screen.addresses.isEmpty {
            KitSection(note: screen.addresses.contains(where: \.isForStrangers) ? sidecarText("go_app_strangers") : nil) {
                KitRows(rows: screen.addresses) { GoAppAddressRow(address: $0) }
            }
        }
    }

    // MARK: what it printed

    private func logTail(_ screen: GoAppScreen) -> some View {
        KitSection(
            title: sidecarText("go_app_log"),
            action: log?.hasMore == true
                ? KitAction(label: sidecarText("bot_agents_show_all")) {
                    links.open(.programPage(.goAppLog(
                        key: key, deviceId: screen.logDeviceId, deviceName: screen.logDeviceName
                    )))
                } : nil
        ) {
            GoAppLogTail(screen: log, deviceName: screen.logDeviceName)
        }
    }

    // MARK: what it may do

    @ViewBuilder
    private func may(_ screen: GoAppScreen) -> some View {
        KitSection(title: sidecarText("go_app_may")) {
            if screen.permissions.isEmpty {
                KitNote(text: sidecarText("go_app_nothing_allowed"))
            } else {
                KitRows(rows: screen.permissions) { permission in
                    KitRow(
                        title: GoAppWords.title(permission), supporting: GoAppWords.allows(permission),
                        end: withdraw(permission, screen), isWhole: true
                    )
                }
            }
        }
        if screen.canSpend || screen.dayBudgetNanoUsd != 0 || screen.spentTodayNanoUsd != 0 {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("overrun_daily"),
                        end: .go(
                            screen.dayBudgetNanoUsd == 0
                                ? sidecarText("go_app_budget_none") : GoAppWords.money(screen.dayBudgetNanoUsd)
                        )
                    ) { isBudgeting = true }
                    KitRow(
                        title: sidecarText("go_app_spent_today"),
                        end: .value(GoAppWords.money(screen.spentTodayNanoUsd))
                    )
                }
            }
        }
    }

    private func withdraw(_ permission: GoAppScreen.Permission, _ screen: GoAppScreen) -> KitEnd {
        if screen.makingId == SdkSidecarGoAppDoWithdraw, screen.makingKey == permission.id {
            return .busy
        }
        return .act(KitAction(label: sidecarText("attached_withdraw"), isDanger: true, isEnabled: !screen.isMaking) {
            asked = GoAppWords.withdraw(permission, from: screen) { controller?.withdraw(permission) }
        })
    }

    // MARK: its source, always open to see and to edit

    private func source(_ screen: GoAppScreen) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("go_app_source"), supporting: GoAppWords.source(screen),
                    end: .go(screen.file.map { sidecarSize($0.byteCount) })
                ) { links.open(.programPage(.goAppSource(key: key))) }
            }
        }
    }

    // MARK: what it did

    @ViewBuilder
    private func did(_ screen: GoAppScreen) -> some View {
        if !screen.acts.isEmpty {
            KitSection(title: sidecarText("go_app_did")) {
                KitRows(rows: screen.acts) { act in
                    KitRow(
                        title: act.thing.isEmpty ? act.call : act.thing,
                        supporting: KitRules.facts([act.thing.isEmpty ? nil : act.call, act.at.map { sidecarWhen($0) }]),
                        end: GoAppWords.end(act)
                    )
                }
            }
        }
    }
}

// MARK: the parts that its pages share

/// What stands in the place of a page that isn't read, or over an old one.
struct GoAppRead: View {
    let shown: KitShown
    let onRetry: () -> Void

    var body: some View {
        if shown.body != .content || shown.stale != .none {
            KitSection {
                KitRead(
                    shown: shown,
                    words: GoAppWords.read(
                        shown, none: sidecarText("go_app_not_found"), failed: sidecarText("go_apps_failed")
                    ),
                    skeletonCount: 6, onRetry: onRetry
                ) {}
            }
        }
    }
}

struct GoAppRunButton: View {
    let screen: GoAppScreen
    let controller: GoAppController?

    var body: some View {
        KitButton(
            action: KitAction(label: sidecarText("programs_run"), isEnabled: screen.canRun) { controller?.run() },
            weight: .primary, isFullWidth: true, isBusy: screen.makingId == SdkSidecarGoAppDoRun
        )
    }
}

struct GoAppBuildButton: View {
    let screen: GoAppScreen
    let controller: GoAppController?

    var body: some View {
        KitButton(
            action: KitAction(label: GoAppWords.build(screen.file), isEnabled: screen.canBuild) { controller?.build() },
            weight: .primary, isFullWidth: true, isBusy: screen.makingId == SdkSidecarGoAppDoBuild
        )
    }
}

/// What a build does now, and how far it is where that is known.
struct GoAppBuildLine: View {
    let build: GoAppScreen.Build

    var body: some View {
        KitProgressLines(
            progress: 0 < build.totalCount
                ? KitRules.progress(done: build.doneCount, failed: 0, total: build.totalCount) : nil,
            dot: .working,
            words: GoAppWords.phase(build) ?? ""
        )
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
    }
}

/// Its Go version has a security hole that is known.
struct GoAppHole: View {
    let screen: GoAppScreen
    let controller: GoAppController?

    var body: some View {
        let cannot = GoAppWords.cannotBuild(screen)
        KitAttention(
            title: sidecarText("go_app_hole"),
            message: cannot,
            actions: cannot != nil ? [] : [
                KitAction(label: sidecarText("go_app_rebuild"), isEnabled: screen.canBuild) { controller?.build() },
            ]
        )
    }
}

/// Why the last thing that was asked for wasn't done, said as it comes.
struct GoAppProblem: View {
    let problem: GoAppScreen.Problem?

    var body: some View {
        if let words = GoAppWords.problem(problem) {
            KitSection {
                KitNote(text: words, tone: .danger)
                    .onAppear { KitAnnouncement.say(words) }
                    .onChange(of: words) { KitAnnouncement.say($0) }
            }
        }
    }
}

private struct GoAppAddressRow: View {
    @Environment(\.openURL) private var openURL

    let address: GoAppScreen.Address

    var body: some View {
        KitRow(
            title: sidecarAddress(address.host),
            supporting: KitRules.facts([
                GoAppWords.audience(address.audienceId), GoAppWords.until(address.expiresAt),
            ]),
            end: .menu(
                [
                    KitAction(label: String(localized: "Copy address")) { KitCopy.copy(address.url) },
                    KitAction(label: String(localized: "Open")) {
                        if let url = URL(string: address.url) {
                            openURL(url)
                        }
                    },
                ],
                label: "\(sidecarText("burner_more")), \(address.host)"
            ),
            isWhole: true
        )
    }
}
