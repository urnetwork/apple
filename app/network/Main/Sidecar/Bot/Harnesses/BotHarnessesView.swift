//
//  BotHarnessesView.swift
//  URnetwork
//
//  Where agents run (DESIGN-UI T2): this device's harness and its key for the
//  others, then the harnesses of the person's other devices and enclaves, each
//  with its state and its agents.
//

import SwiftUI
import URnetworkSdk

struct BotHarnessesView: View {
    /// T3: the plan sheets have its flow, for the network's own enclaves too
    @Environment(\.computePlans) private var plans

    /// the harness whose agents open over the list, "" for none
    let openId: String
    let onSkills: () -> Void

    var body: some View {
        SidecarScreen(open: BotHarnessesController.init) { screen, controller in
            BotHarnessesPage(screen: screen, controller: controller, openId: openId, onSkills: onSkills) {
                plans?.openEnclave(isIndexer: false)
            }
        }
    }
}

private struct BotHarnessesPage: View {
    @Environment(\.botOpenRemote) private var openRemote
    @State private var query = ""
    /// the harness whose agents are open, "" for none
    @State private var openId: String

    let screen: BotHarnessesScreen?
    let controller: BotHarnessesController?
    let onSkills: () -> Void
    let onCreate: () -> Void

    init(
        screen: BotHarnessesScreen?, controller: BotHarnessesController?, openId: String,
        onSkills: @escaping () -> Void, onCreate: @escaping () -> Void
    ) {
        self.screen = screen
        self.controller = controller
        self.onSkills = onSkills
        self.onCreate = onCreate
        _openId = State(initialValue: openId)
    }

    /// a list of this many has no search and no filters
    private static let smallCount = 12

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        list
            .botPage(
                title: sidecarText("bot_harnesses_title"),
                primary: KitAction(label: sidecarText("bot_harnesses_create"), run: onCreate),
                menu: [KitAction(label: sidecarText("skills_featured"), run: onSkills)]
            )
            .sidecarSheet(screen?.harnesses.rows.first { $0.id == openId }, id: \.id, onClose: { openId = "" }) {
                BotHarnessSessionsSheet(harness: $0) { session in
                    // the page that opens takes the sheet's place
                    openId = ""
                    openRemote(session)
                }
            }
            .sidecarSheet(
                screen?.key.flatMap { $0.isShown ? $0 : nil }, id: { "\($0.review)" },
                onClose: {
                    // put away is an answer too, where none was given
                    if let key = screen?.key, key.isShown, !key.isSending {
                        controller?.decide(key, isAgreed: false)
                    }
                }
            ) { BotHarnessKeySheet(key: $0, controller: controller) }
            .onChange(of: query) { controller?.search(filterId: screen?.filterId ?? "", text: $0) }
            .kitOnChange(of: controller.map(ObjectIdentifier.init)) { _ in
                // a new controller is told again what the page holds
                if !query.isEmpty {
                    controller?.search(filterId: "", text: query)
                }
            }
    }

    private var list: some View {
        KitWindowList(
            rows: shown.body == .content ? screen?.harnesses ?? SidecarRows() : SidecarRows(),
            newest: .first,
            failed: sidecarText("remote_harnesses_failed"),
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { harness in
            row(harness)
        } head: {
            VStack(alignment: .leading, spacing: KitSpace.gap(.block)) {
                KitGroup {
                    BotHarnessHereRow(here: screen?.here)
                    if let screen {
                        BotHarnessKeyRow(key: screen.key, isEnabled: screen.here?.isOpen ?? false) {
                            controller?.reviewKey()
                        }
                    }
                }
                KitSection(title: sidecarText("remote_harnesses_devices")) {
                    if let screen, shown.body == .content {
                        narrow(screen)
                    }
                    // said in the place of a list that would look empty
                    let denied = BotHarnessWords.denied(screen?.devicesDeniedById ?? "")
                    if let denied, shown.body == .content {
                        KitMessage(text: denied)
                    }
                    KitRead(
                        shown: shown,
                        words: .page(
                            empty: denied ?? sidecarText("remote_harnesses_none"),
                            failed: sidecarText("remote_harnesses_failed"),
                            unavailable: shown.errorId == SdkSidecarHarnessErrorRefused
                                ? sidecarText("remote_harnesses_refused") : sidecarText("remote_harnesses_failed"),
                            notAllowed: sidecarText("remote_harnesses_refused")
                        ),
                        skeletonCount: 3,
                        onRetry: { controller?.retry() }
                    ) {}
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }

    @ViewBuilder
    private func narrow(_ screen: BotHarnessesScreen) -> some View {
        if Self.smallCount < screen.count {
            KitSearch(text: $query, label: sidecarText("bot_harnesses_search"))
            KitCounts(
                counts: [
                    KitCount(
                        id: SdkSidecarHarnessFilterWorking, label: sidecarText("bot_harnesses_working"),
                        count: screen.workingCount, tone: .info
                    ),
                    KitCount(
                        id: SdkSidecarHarnessFilterReady, label: sidecarText("bot_harnesses_ready"),
                        count: screen.readyCount, tone: .good
                    ),
                    KitCount(
                        id: SdkSidecarHarnessFilterAway, label: sidecarText("remote_harnesses_state_not_answering"),
                        count: screen.awayCount, tone: .neutral
                    ),
                ],
                selected: [screen.filterId],
                onToggle: { controller?.search(filterId: $0 == screen.filterId ? "" : $0, text: query) }
            )
        }
        if screen.isNoMatch {
            KitMessage(text: sidecarText("bot_harnesses_no_match"))
        }
        if 0 < screen.workingCount {
            // a session there is joined from T9
            KitNote(text: sidecarText("remote_harnesses_join_hint"))
        }
    }

    private func row(_ harness: BotHarnessesScreen.Harness) -> some View {
        KitRow(
            title: BotHarnessWords.name(harness),
            supporting: BotHarnessWords.denied(harness.deniedById)
                ?? (harness.isTierOff ? sidecarText("model_tiers_enclave_off")
                    : BotHarnessWords.sessions(harness.sessions.count, statusId: harness.statusId)),
            end: BotHarnessWords.status(harness.statusId),
            pill: ModelTierWords.pill(harness.tierId),
            action: harness.sessions.isEmpty ? nil : { openId = harness.id }
        ) {
            KitRowIcon(systemImage: harness.isEnclave ? "memorychip" : "desktopcomputer")
        }
    }
}

private struct BotHarnessHereRow: View {
    let here: BotHarnessesScreen.Here?

    var body: some View {
        KitRow(
            title: sidecarText("bot_run_this_device"),
            supporting: here.flatMap { BotHarnessWords.sessions($0.sessionCount, statusId: $0.statusId) },
            end: end
        ) {
            KitRowIcon(systemImage: Self.device)
        }
    }

    private var end: KitEnd {
        guard let here else { return .none }
        switch here.statusId {
        case SdkSidecarHarnessWorking: return .status(.working, sidecarText("bot_harnesses_working"))
        case SdkSidecarHarnessReady: return .status(.good, sidecarText("bot_harnesses_ready"))
        default: return .status(.offline, sidecarText("bot_harnesses_not_ready"))
        }
    }

    #if os(iOS)
    private static let device = "iphone"
    #else
    private static let device = "desktopcomputer"
    #endif
}

/// This device's key for outgoing connections. Listing the devices never
/// registers it: that is a review of its own.
private struct BotHarnessKeyRow: View {
    let key: BotHarnessesScreen.Key?
    let isEnabled: Bool
    let onReview: () -> Void

    var body: some View {
        KitRow(
            title: sidecarText("bot_harnesses_key_review"),
            supporting: supporting,
            end: key?.isBusy == true ? .busy : .go(),
            isEnabled: isEnabled,
            action: onReview
        )
    }

    private var supporting: String? {
        switch key?.stateId {
        case SdkSidecarHarnessKeyRegistered: return sidecarText("bot_harnesses_key_registered")
        case SdkSidecarHarnessKeyFailed: return sidecarText("bot_harnesses_key_failed")
        default: return nil
        }
    }
}

/// What is registered, whole, before the person agrees to exactly it.
private struct BotHarnessKeySheet: View {
    let key: BotHarnessesScreen.Key
    let controller: BotHarnessesController?

    var body: some View {
        KitSheet(heading: sidecarText("bot_harnesses_key_confirm")) {
            KitGroup {
                KitFacts(facts: [
                    KitFact(label: String(localized: "Network"), value: key.networkId),
                    KitFact(label: String(localized: "Device"), value: key.deviceId),
                    KitFact(label: sidecarText("bot_harnesses_key_fingerprint"), value: key.fingerprint),
                ])
            }
            KitNote(text: sidecarText("bot_harnesses_key_scope"))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !key.isSending) {
                    controller?.decide(key, isAgreed: false)
                },
                primary: KitAction(label: sidecarText("bot_harnesses_key_confirm")) {
                    controller?.decide(key, isAgreed: true)
                },
                isBusy: key.isSending
            )
        }
        .interactiveDismissDisabled(key.isSending)
    }
}

/// What runs on one harness, each agent the way to its session.
private struct BotHarnessSessionsSheet: View {
    let harness: BotHarnessesScreen.Harness
    let onOpen: (BotRemoteSession) -> Void

    var body: some View {
        KitSheet(heading: BotHarnessWords.name(harness)) {
            LazyVStack(spacing: 0) {
                KitRows(rows: harness.sessions) { agent in
                    KitRow(
                        title: agent.name.isEmpty ? agent.id : agent.name,
                        supporting: KitRules.facts([agent.model, BotHarnessWords.agents(agent.agentCount)]),
                        end: BotHarnessWords.agent(agent.statusId)
                    ) { onOpen(harness.session(of: agent)) }
                }
            }
        } foot: {}
    }
}

extension BotHarnessesScreen.Harness {
    func session(of agent: BotHarnessesScreen.Agent) -> BotRemoteSession {
        BotRemoteSession(
            harnessId: id, agentId: agent.id, runId: agent.runId, holderName: name, label: agent.name
        )
    }
}

enum BotHarnessWords {
    /// Why a device is kept apart: a setting of the network, or what this
    /// computer can't do. Nil for none, and for one that this build has no
    /// words for.
    static func denied(_ deniedById: String) -> String? {
        switch deniedById {
        case SdkSidecarHarnessDeniedByFeature: return sidecarText("bot_harnesses_denied_feature")
        case SdkSidecarHarnessDeniedByPolicy: return sidecarText("bot_harnesses_denied_policy")
        case SdkSidecarErrorUnsupported: return sidecarText("ur_older_than_app")
        case _ where SdkSidecarUnlockKindOf(deniedById) == SdkSidecarUnlockKindCannotAsk:
            // this computer has no unlock to ask the person for
            return sidecarText("unlock_unsupported")
        default: return nil
        }
    }

    /// How many sessions a harness has. That it has none is said only of one that
    /// answers.
    static func sessions(_ count: Int, statusId: String) -> String? {
        if 0 < count {
            return sidecarText("bot_harnesses_sessions", count)
        }
        return [SdkSidecarHarnessReady, SdkSidecarHarnessWorking].contains(statusId)
            ? sidecarText("bot_harnesses_no_sessions") : nil
    }

    /// How many agents share a session, nil for one that works alone.
    static func agents(_ count: Int) -> String? {
        1 < count ? sidecarText("bot_harnesses_agents", count) : nil
    }

    static func name(_ harness: BotHarnessesScreen.Harness) -> String {
        harness.name.isEmpty ? sidecarText("remote_harnesses_unnamed") : harness.name
    }

    static func status(_ statusId: String) -> KitEnd {
        let now = state(statusId)
        return .status(now.dot, now.words)
    }

    /// The same for a row whose end says something else.
    static func state(_ statusId: String) -> (dot: KitDot, words: String) {
        switch statusId {
        case SdkSidecarHarnessWorking: return (.working, sidecarText("bot_harnesses_working"))
        case SdkSidecarHarnessReady: return (.good, sidecarText("remote_harnesses_state_reachable"))
        case SdkSidecarHarnessDenied: return (.offline, sidecarText("bot_run_denied"))
        case SdkSidecarHarnessNotAnswering: return (.offline, sidecarText("remote_harnesses_state_not_answering"))
        case SdkSidecarHarnessStopped: return (.idle, sidecarText("bot_harnesses_not_ready"))
        default: return (.idle, sidecarText("remote_harnesses_state_unknown"))
        }
    }

    static func agent(_ statusId: String) -> KitEnd {
        switch statusId {
        case SdkSidecarHarnessAgentWorking: return .status(.working, sidecarText("bot_agent_status_working"))
        case SdkSidecarHarnessAgentWaiting: return .status(.waiting, sidecarText("bot_agent_status_waiting"))
        case SdkSidecarHarnessAgentBlocked: return .status(.caution, sidecarText("bot_agent_status_blocked"))
        case SdkSidecarHarnessAgentOffline: return .status(.offline, sidecarText("bot_agent_status_offline"))
        default: return .status(.idle, sidecarText("bot_agent_status_idle"))
        }
    }
}
