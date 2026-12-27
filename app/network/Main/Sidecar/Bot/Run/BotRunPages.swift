//
//  BotRunPages.swift
//  URnetwork
//
//  The controllers of T1, for the person signed in: the run around its
//  transcript, the transcript of the session shown, its deadline, what it
//  asked and what it waits for. The run's controller says which session
//  shows, and the others follow it: each session has a transcript of its own.
//

import Combine
import SwiftUI
import URnetworkSdk

typealias BotHolder<Controller: SidecarScreenController> = SidecarScreenHolder<SidecarSource, Controller>

@MainActor
final class BotRunPages: ObservableObject {
    let run = BotHolder(BotRunController.init)
    let deadline = BotHolder(BotDeadlineController.init)
    let questions = BotHolder(BotQuestionsController.init)
    let requests = BotHolder(BotRequestsController.init)
    /// what this run's agent asks the person to approve
    let approvals = BotHolder(BotApprovalsController.init)
    /// what runs would send although their review failed (T71)
    let deliveries = BotHolder(BotDeliveriesController.init)
    let leftOpen = BotHolder(BotLeftOpenCountController.init)
    /// the week's notice of it, for where the system can't show it (T72)
    let leftOpenNotice = BotHolder(BotLeftOpenNoticeController.init)
    /// enclaves that the app was closed over while it made them
    let unfinished = BotHolder(CloudUnfinishedController.init)
    /// the network's storage, closed in its enclave until the person opens it
    let storageEnclave = BotHolder(StorageEnclaveController.init)
    /// settings that wait for the person since a device was removed
    let settingsToConfirm = BotHolder(SettingsToConfirmController.init)
    /// the runs in sessions of other harnesses (T19)
    let attached = BotHolder(BotAttachedController.init)

    /// the session shown, "" for none, and its run, "" before the first
    @Published private(set) var agentId = ""
    @Published private(set) var runId = ""
    /// of the session shown: with none they never open
    @Published private(set) var thread: BotHolder<BotThreadController>
    @Published private(set) var plan: BotHolder<BotRunPlanController>
    /// the secrets that were found in the run shown (T38)
    @Published private(set) var privacy: BotHolder<PrivacyController>
    let redaction = BotRedaction()
    /// finds the files that the session's answers name, nil for no session
    @Published private(set) var files: BotNamedFiles?

    let kept: BotRunKept

    /// what the holders follow
    private var source: SidecarSource?
    private var sourceId: AnyHashable?
    private var filesOf: AnyHashable?
    private var isShown = false
    private var isForeground = true

    private weak var resumed: BotRunController?
    private var draftVersion: Int64 = 0
    /// the controller showed a session: none after it is what the person asked
    private var hadSession = false
    private var subscriptions: Set<AnyCancellable> = []

    init(kept: BotRunKept) {
        self.kept = kept
        thread = Self.thread(of: "")
        plan = Self.plan(of: "", runId: "")
        privacy = Self.privacy(ofRun: "")
        run.$screen
            .sink { [weak self] in self?.follow($0) }
            .store(in: &subscriptions)
        // one that opens again, as after a pause, is told again
        let told = BotAgentTold()
        Publishers.CombineLatest($agentId, deadline.$screen)
            .sink { [deadline] agentId, _ in told.tell(agentId, to: deadline.controller) { $0.setAgent(agentId) } }
            .store(in: &subscriptions)
        Publishers.CombineLatest($agentId, questions.$screen)
            .sink { [questions] agentId, _ in told.tell(agentId, to: questions.controller) { $0.setAgent(agentId) } }
            .store(in: &subscriptions)
        Publishers.CombineLatest($agentId, requests.$screen)
            .sink { [requests] agentId, _ in told.tell(agentId, to: requests.controller) { $0.setAgent(agentId) } }
            .store(in: &subscriptions)
        Publishers.CombineLatest($agentId, approvals.$screen)
            .sink { [approvals] agentId, _ in
                // no session is every agent to it, whose requests are the feed's to show
                guard !agentId.isEmpty else { return }
                told.tell(agentId, to: approvals.controller) { $0.setAgent(agentId) }
            }
            .store(in: &subscriptions)
    }

    // MARK: following

    /// Follows the app's Sidecar while T1 shows. Each holder forgets what it
    /// showed once that is another one's.
    func follow(_ host: SidecarHost, isShown: Bool) {
        if let account = host.ready?.account {
            kept.belong(networkId: account.networkId, deviceClientId: account.deviceClientId)
        }
        source = host.source
        sourceId = host.ready.map { AnyHashable($0.id) }
        self.isShown = isShown
        run.follow(source, id: sourceId, isShown: isShown)
        deadline.follow(source, id: sourceId, isShown: isShown)
        questions.follow(source, id: sourceId, isShown: isShown)
        requests.follow(source, id: sourceId, isShown: isShown)
        approvals.follow(source, id: sourceId, isShown: isShown)
        deliveries.follow(source, id: sourceId, isShown: isShown)
        leftOpen.follow(source, id: sourceId, isShown: isShown)
        leftOpenNotice.follow(source, id: sourceId, isShown: isShown)
        unfinished.follow(source, id: sourceId, isShown: isShown)
        storageEnclave.follow(source, id: sourceId, isShown: isShown)
        settingsToConfirm.follow(source, id: sourceId, isShown: isShown)
        attached.follow(source, id: sourceId, isShown: isShown)
        thread.follow(source, id: sourceId, isShown: isShown)
        plan.follow(source, id: sourceId, isShown: isShown)
        privacy.follow(source, id: sourceId, isShown: isShown)
        findFiles()
    }

    /// On another Sidecar, or of another session, nothing that was found
    /// counts.
    private func findFiles() {
        guard filesOf != sourceId || files?.agentId ?? "" != agentId else { return }
        filesOf = sourceId
        files = agentId.isEmpty ? nil : source.map { BotNamedFiles($0, agentId: agentId) }
    }

    /// Agents of a phone answer only while the app is in front.
    func setForeground(_ isForeground: Bool) {
        self.isForeground = isForeground
        run.controller?.setForeground(isForeground)
    }

    private func follow(_ screen: BotRunScreen?) {
        if let controller = run.controller, controller !== resumed {
            resumed = controller
            hadSession = false
            draftVersion = screen?.draftVersion ?? 0
            controller.setForeground(isForeground)
            if !kept.agentId.isEmpty {
                controller.show(agentId: kept.agentId)
            }
            if !kept.draft.isEmpty {
                controller.setDraft(kept.draft)
            }
        } else if let screen, draftVersion < screen.draftVersion {
            // sent, or taken for a command
            draftVersion = screen.draftVersion
            kept.type(screen.draft)
        }

        let agentId = screen?.session?.agentId ?? ""
        if !agentId.isEmpty {
            hadSession = true
            kept.show(agentId: agentId)
        } else if hadSession, screen != nil {
            hadSession = false
            kept.show(agentId: "")
        }
        let runId = screen?.session?.runId ?? ""
        let isOther = agentId != self.agentId
        let isOtherRun = runId != self.runId
        guard isOther || isOtherRun else { return }
        self.agentId = agentId
        self.runId = runId
        if isOther {
            thread.follow(nil, id: nil, isShown: false)
            thread = Self.thread(of: agentId)
            thread.follow(source, id: sourceId, isShown: isShown)
            findFiles()
        }
        plan.follow(nil, id: nil, isShown: false)
        plan = Self.plan(of: agentId, runId: runId)
        plan.follow(source, id: sourceId, isShown: isShown)
        if isOtherRun {
            privacy.follow(nil, id: nil, isShown: false)
            privacy = Self.privacy(ofRun: runId)
            privacy.follow(source, id: sourceId, isShown: isShown)
        }
    }

    private static func thread(of agentId: String) -> BotHolder<BotThreadController> {
        BotHolder { agentId.isEmpty ? nil : BotThreadController($0, agentId: agentId) }
    }

    private static func plan(of agentId: String, runId: String) -> BotHolder<BotRunPlanController> {
        BotHolder { agentId.isEmpty || runId.isEmpty ? nil : BotRunPlanController($0, agentId: agentId, runId: runId) }
    }

    private static func privacy(ofRun runId: String) -> BotHolder<PrivacyController> {
        BotHolder { runId.isEmpty ? nil : PrivacyController($0, run: runId) }
    }

    // MARK: what the person does

    /// Another session of this device's harness, "" for a new one. T1 may be
    /// under the page that chose it.
    func show(agentId: String) {
        kept.show(agentId: agentId)
        run.controller?.show(agentId: agentId)
    }

    func type(_ text: String) {
        kept.type(text)
        run.controller?.setDraft(text)
    }

    func command(_ id: String) {
        if id == SdkSidecarBotCommandNew {
            kept.show(agentId: "")
        }
        run.controller?.runCommand(id)
    }
}

/// Which agent each controller was told of last.
@MainActor
private final class BotAgentTold {
    private var agentIds: [ObjectIdentifier: (agentId: String, controller: () -> AnyObject?)] = [:]

    func tell<Controller: AnyObject>(_ agentId: String, to controller: Controller?, _ set: (Controller) -> Void) {
        agentIds = agentIds.filter { $0.value.controller() != nil }
        guard let controller, agentIds[ObjectIdentifier(controller)]?.agentId != agentId else { return }
        agentIds[ObjectIdentifier(controller)] = (agentId, { [weak controller] in controller })
        set(controller)
    }
}

/// Runs T1's controllers while it shows: not under another page, not behind
/// another tab, and not with the app in the background.
struct BotRunFollowing: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var host: SidecarHost
    @State private var isOnScreen = false

    let pages: BotRunPages

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                foreground(scenePhase)
                pages.follow(host, isShown: presentationActive)
            }
            .onDisappear {
                isOnScreen = false
                pages.follow(host, isShown: false)
            }
            .onChange(of: presentationActive) { pages.follow(host, isShown: isOnScreen && $0) }
            .kitOnChange(of: host.ready?.id) { _ in pages.follow(host, isShown: isOnScreen && presentationActive) }
            .onChange(of: scenePhase) { foreground($0) }
    }

    private func foreground(_ phase: ScenePhase) {
        #if os(iOS)
        pages.setForeground(phase != .background)
        #else
        // a Mac's agents work on behind a closed window
        pages.setForeground(true)
        #endif
    }
}
