//
//  BotRunView.swift
//  URnetwork
//
//  The Bot tab's first page (DESIGN-UI T1): the session and what it runs on,
//  the run's transcript, what waits on the person, and the composer. All of
//  the last scrolls among itself, and leaves two lines of the transcript in
//  view. Each part watches its own controller, so a word that comes touches one
//  row.
//

import SwiftUI
import URnetworkSdk

struct BotRunView: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @Environment(\.openURL) private var openURL

    @ObservedObject var pages: BotRunPages
    let open: (BotRoute) -> Void

    /// what the page itself opened over the run
    @State private var opened: BotRunOpened?
    /// something waits for the person's word
    @State private var isWaiting = false
    /// the hidden message being reviewed, by its entries, "" for none
    @State private var reviewed = ""

    var body: some View {
        BotConversation { room in
            // where a decision waits in a low window it has the room, and the
            // head stands under it
            if !room.isLow || !isWaiting {
                named(room)
            }
            if !room.isLow {
                BotRunDeadline(
                    agentId: pages.agentId, deadline: pages.deadline, thread: pages.thread, room: room, opened: $opened
                )
            }
        } transcript: {
            BotRunTranscript(
                run: pages.run, thread: pages.thread, requests: pages.requests,
                agentId: pages.agentId, links: links
            )
            // another session starts at its newest row, with nothing open
            .id(pages.agentId)
            .environment(\.botNamedFiles, pages.files)
        } cards: { room in
            BotRunCards(
                pages: pages, room: room, opened: $opened, isWaiting: $isWaiting,
                onPrivacy: { deepLinkRouter.open(.place(.account([.sidecar(.privacy(.privacy))]))) },
                onAttached: { open(.attachedRuns(runId: $0)) },
                onKey: { open(.account(.plans(.key($0)))) },
                onConnect: { open(.account(.connectedServices(.asked($0.service)))) },
                onCredit: { open(.account(.computeBalance(.home))) }
            ) {
                named(room)
            }
        } foot: { room in
            BotRunFoot(
                run: pages.run, thread: pages.thread, kept: pages.kept, most: room.mostForLines(isWaiting: isWaiting),
                onType: pages.type, onCommand: pages.command, modelWay: modelWay
            )
        }
        .modifier(BotRedacting(privacy: pages.privacy, redaction: pages.redaction, runId: pages.runId))
        .modifier(BotRunOver(
            pages: pages, run: pages.run, thread: pages.thread, deadline: pages.deadline, requests: pages.requests,
            attached: pages.attached, ways: ways, opened: $opened
        ))
        .modifier(BotRunOpens(run: pages.run, agentId: pages.agentId, open: open))
        .modifier(BotRunFollowing(pages: pages))
        .modifier(HiddenTextOpening(entryIds: $reviewed))
        .navigationTitle(Text(verbatim: sidecarText("tab_bot")))
        #if os(iOS)
        // its own head stands there, with the session's name
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// The session, what it runs on, and how far along its run is.
    @ViewBuilder
    private func named(_ room: BotRoom) -> some View {
        BotRunHead(
            run: pages.run, leftOpen: pages.leftOpen, room: room, ways: ways, onCommand: pages.command
        )
        BotRunWork(plan: pages.plan, isShort: room.isLow, onOpen: openPlan)
        if !room.isLow {
            BotStorageEnclave(
                enclave: pages.storageEnclave,
                onMachine: { open(.account(.cloud(.machines(machineId: $0)))) },
                // off a computer that soon can't hold it: no move stands yet
                onMove: { open(.account(.storage(.moveTo(.device)))) }
            )
            SettingsToConfirmNotice(settings: pages.settingsToConfirm) { open(.account(.settingsToConfirm)) }
            BotLeftOpenNoticeRow(notices: pages.leftOpenNotice) { open(.everythingLeftOpen) }
            BotUnfinishedEnclave(unfinished: pages.unfinished) {
                open(.account(.cloud(.machines(machineId: ""))))
            }
            BotRunSuggestion(run: pages.run) { open(.models) }
        }
    }

    private var ways: BotRunWays {
        BotRunWays(
            sessions: { open(.sessions(query: "")) },
            harnesses: { open(.harnesses()) },
            models: { open(.models) },
            plans: { open(.account(.plans(.home))) },
            agents: { open(.agents) },
            balance: { deepLinkRouter.open(.place(.account([.sidecar(.computeBalance(.home))]))) },
            programs: { open(.programs) },
            leftOpen: { open(.everythingLeftOpen) },
            unsavedWork: { open(.unsavedWork) },
            amplifiers: { open(.amplifiers(agentId: $0)) },
            fallback: { open(.fallback) },
            details: { opened = .details },
            erase: pages.runId.isEmpty
                ? nil : { [runId = pages.runId] in open(.account(.privacy(.erase(.session(runId: runId))))) }
        )
    }

    private func modelWay(_ wayId: String) -> (() -> Void)? {
        switch wayId {
        // the list of models downloads it
        case SdkSidecarNoModelWayDownload: return { open(.models) }
        case SdkSidecarNoModelWayPlans: return { open(.account(.plans(.home))) }
        case SdkSidecarNoModelWayComputer: return { open(.harnesses()) }
        default: return nil
        }
    }

    private var links: BotThreadLinks {
        BotThreadLinks(
            page: BotThreadLinks.page(openURL),
            output: { pages.thread.controller?.readOutput($0) },
            stopJob: { pages.run.controller?.stopJob($0) },
            file: { open(.file(FileEditorTarget(words: $0, agentId: $1))) },
            erase: { open(.account(.privacy(.erase(.message(runId: $0, entryIds: $1))))) },
            review: { reviewed = $0 },
            leftOpen: { open(.leftOpen(agentId: pages.agentId, runId: pages.runId, itemId: $0)) },
            plan: openPlan,
            models: { open(.models) },
            calendars: { open(.account(.calendars(.home))) },
            disclosure: { pages.requests.controller?.readDisclosure($0) }
        )
    }

    private func openPlan() {
        if !pages.agentId.isEmpty, !pages.runId.isEmpty {
            open(.plan(agentId: pages.agentId, runId: pages.runId))
        }
    }
}

/// What the page opens over the run by itself; the run's controller opens the
/// others.
enum BotRunOpened: Equatable {
    case details
    /// the notice of a request, whole
    case disclosure(requestId: String)
    /// another time for this run's deadline
    case due(runId: String)
}

// MARK: the transcript

private struct BotRunTranscript: View {
    @EnvironmentObject private var host: SidecarHost

    @ObservedObject var run: BotHolder<BotRunController>
    @ObservedObject var thread: BotHolder<BotThreadController>
    @ObservedObject var requests: BotHolder<BotRequestsController>
    let agentId: String
    let links: BotThreadLinks

    var body: some View {
        if host.isOff {
            // what the device can't do, and what helps where something does
            SidecarHostStateView()
        } else {
            let lines = requests.screen.flatMap { $0.agentId == agentId ? $0.disclosureLines : nil } ?? [:]
            BotTranscript(
                rows: thread.screen?.rows ?? SidecarRows(),
                disclosures: lines,
                links: links,
                acts: run.screen?.acts,
                hasNewest: !agentId.isEmpty,
                onOlder: { thread.controller?.loadOlder() },
                onNewer: { thread.controller?.loadNewer() },
                onNewest: { thread.controller?.goToNewest() },
                onAtNewest: { thread.controller?.setAtNewest($0) }
            ) {
                head
            }
        }
    }

    /// What the harness or the transcript's read says over the rows, which
    /// stay to be read.
    @ViewBuilder
    private var head: some View {
        let ask = sidecarText("bot_run_ask")
        let shown = run.screen?.shown ?? .loading
        if shown.body != .content {
            KitRead(
                shown: shown,
                words: .page(empty: ask, failed: sidecarText("bot_run_open_failed")),
                onRetry: { run.controller?.retry() }
            ) {}
        } else if agentId.isEmpty {
            KitMessage(text: ask)
        } else {
            KitRead(
                shown: thread.screen?.shown ?? .loading,
                words: .page(
                    empty: ask, failed: sidecarText("something_went_wrong"), unavailable: sidecarText("bot_run_gone_away")
                ),
                onRetry: { thread.controller?.refresh() }
            ) {}
        }
        if !agentId.isEmpty {
            ForEach(thread.screen?.notChecked ?? []) {
                KitPageNote(BotRunWords.notChecked(deviceName: $0.deviceName))
            }
        }
        if thread.screen?.isOlderUnavailable == true {
            KitPageNote(sidecarText("bot_run_trimmed"))
        }
    }
}

// MARK: over and under it

/// How far along the session's run is, and whether anything works on it now
/// (T26). A run without a plan has one line for what it did so far, and none
/// where it did nothing and does nothing.
private struct BotRunWork: View {
    @ObservedObject var plan: BotHolder<BotRunPlanController>
    let isShort: Bool
    let onOpen: () -> Void

    var body: some View {
        if let status = plan.screen?.status, status.isShownOverRun {
            Button(action: onOpen) {
                lines(status)
                    .padding(.vertical, isShort ? KitSpace.xs : KitSpace.s)
                    .frame(minHeight: KitSpace.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(verbatim: sidecarText("bot_work_open_plan")))
        }
    }

    @ViewBuilder
    private func lines(_ status: BotWorkStatus) -> some View {
        if status.hasNoPlan {
            BotWorkNoPlanLine(status: status)
        } else {
            BotWorkLines(status: status, isShort: isShort)
        }
    }
}

/// An enclave that was never finished may cost money until the person deletes
/// it, so the line stands here until it is gone.
private struct BotUnfinishedEnclave: View {
    @ObservedObject var unfinished: BotHolder<CloudUnfinishedController>
    let onOpen: () -> Void

    var body: some View {
        if let count = unfinished.screen?.count, 0 < count {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("cloud_unfinished_title"), end: .go(), isWhole: true, action: onOpen)
                }
            }
        }
    }
}

/// The network's storage is closed in its enclave, or soon will be.
private struct BotStorageEnclave: View {
    @ObservedObject var enclave: BotHolder<StorageEnclaveController>
    let onMachine: (String) -> Void
    let onMove: () -> Void

    var body: some View {
        if let line = enclave.screen {
            StorageEnclaveNotice(line: line, controller: enclave.controller, onMachine: onMachine, onMove: onMove)
        }
    }
}

/// The first use of the app's parts, until this one is used (T68).
private struct BotRunSuggestion: View {
    @ObservedObject var run: BotHolder<BotRunController>
    let onModels: () -> Void

    var body: some View {
        if let screen = run.screen, screen.shown.body == .content {
            ComputeSuggestion(isBurner: false, isUsed: screen.session != nil, onStart: onModels)
        }
    }
}

/// What T1 shows of a run's time: its deadline, or for a run without one what
/// it understood.
enum BotRunTime {
    case card(BotDeadlineScreen.Card)
    case intent(BotDeadlineScreen.Intent)

    /// Nil also for what the controller still has of the session before.
    init?(_ screen: BotDeadlineScreen?, agentId: String, isRunning: Bool) {
        guard let screen, !agentId.isEmpty, screen.agentId == agentId, let card = screen.card else { return nil }
        if card.isShown {
            self = .card(card)
        } else if isRunning, let intent = card.intent {
            self = .intent(intent)
        } else {
            return nil
        }
    }
}

private struct BotRunDeadline: View {
    let agentId: String
    @ObservedObject var deadline: BotHolder<BotDeadlineController>
    @ObservedObject var thread: BotHolder<BotThreadController>
    let room: BotRoom
    @Binding var opened: BotRunOpened?

    var body: some View {
        if let screen = deadline.screen,
           let time = BotRunTime(screen, agentId: agentId, isRunning: thread.screen?.isRunning == true) {
            Group {
                switch time {
                case .card(let card):
                    BotDeadlineCard(
                        deadline: screen,
                        card: card,
                        controller: deadline.controller,
                        isFolded: room.isFolded,
                        isBeside: room.isLow && room.isWide,
                        onOpen: { opened = .details },
                        onChange: { opened = .due(runId: card.runId) }
                    )
                case .intent(let intent):
                    BotIntentRow(intent: intent, isShort: room.isFolded) { opened = .details }
                }
            }
            .padding(.vertical, room.isLow ? 0 : KitSpace.s)
        }
    }
}

/// What waits on the person, over the composer. In a low window the deadline
/// stands there too, and while something waits also `under`, which is what
/// heads the transcript otherwise.
private struct BotRunCards<Under: View>: View {
    @ObservedObject var pages: BotRunPages
    @ObservedObject private var thread: BotHolder<BotThreadController>
    @ObservedObject private var approvals: BotHolder<BotApprovalsController>
    @ObservedObject private var deliveries: BotHolder<BotDeliveriesController>
    @ObservedObject private var requests: BotHolder<BotRequestsController>
    @ObservedObject private var questions: BotHolder<BotQuestionsController>
    @ObservedObject private var deadline: BotHolder<BotDeadlineController>
    @ObservedObject private var privacy: BotHolder<PrivacyController>
    @ObservedObject private var attached: BotHolder<BotAttachedController>
    @ObservedObject private var run: BotHolder<BotRunController>
    let room: BotRoom
    @Binding var opened: BotRunOpened?
    @Binding var isWaiting: Bool
    let onPrivacy: () -> Void
    let onAttached: (_ runId: String) -> Void
    let onKey: (_ keyId: String) -> Void
    let onConnect: (BotServiceAsk) -> Void
    let onCredit: () -> Void
    let under: Under

    init(
        pages: BotRunPages, room: BotRoom, opened: Binding<BotRunOpened?>, isWaiting: Binding<Bool>,
        onPrivacy: @escaping () -> Void, onAttached: @escaping (String) -> Void,
        onKey: @escaping (String) -> Void, onConnect: @escaping (BotServiceAsk) -> Void,
        onCredit: @escaping () -> Void, @ViewBuilder under: () -> Under
    ) {
        self.pages = pages
        thread = pages.thread
        approvals = pages.approvals
        deliveries = pages.deliveries
        requests = pages.requests
        questions = pages.questions
        deadline = pages.deadline
        privacy = pages.privacy
        attached = pages.attached
        run = pages.run
        self.room = room
        _opened = opened
        _isWaiting = isWaiting
        self.onPrivacy = onPrivacy
        self.onAttached = onAttached
        self.onKey = onKey
        self.onConnect = onConnect
        self.onCredit = onCredit
        self.under = under()
    }

    var body: some View {
        let waiting = BotRunWaiting(
            agentId: pages.agentId,
            runId: pages.runId,
            thread: thread.screen?.waiting ?? [],
            approvals: approvals.screen,
            deliveries: deliveries.screen,
            requests: requests.screen,
            questions: questions.screen
        )
        // the head has no room for it in a low window
        let hasTime = room.isLow && BotRunTime(
            deadline.screen, agentId: pages.agentId, isRunning: thread.screen?.isRunning == true
        ) != nil
        // what is still held of the run before it doesn't show
        let secrets = privacy.screen.flatMap { !pages.runId.isEmpty && $0.run == pages.runId ? $0 : nil }
        let hasSecrets = secrets?.entries.contains(where: \.canKeep) == true
        let elsewhere = attached.screen?.open ?? []
        let asks = waiting.count + (hasSecrets ? 1 : 0) + elsewhere.filter(\.isAsking).count
        let hasMore = room.isLow || 1 < asks || elsewhere.contains { !$0.isAsking }
        // it stays when nothing is in it, and says that then
        VStack(spacing: 0) {
            if hasTime || 0 < asks || !elsewhere.isEmpty {
                BotCards(most: room.cards) {
                    ForEach(waiting.approvals) { BotApprovalCard(approval: $0, controller: approvals.controller) }
                    ForEach(waiting.deliveries) {
                        BotDeliveryCard(delivery: $0, controller: deliveries.controller, onOpenRun: nil)
                    }
                    ForEach(waiting.elsewhere, id: \.approvalId) { BotApprovalElsewhere(approval: $0) }
                    BotStopAsking(stateId: thread.screen?.stopAskingId ?? "") { thread.controller?.stopAskingAway() }
                    ForEach(waiting.requests) { request in
                        BotRequestCard(
                            request: request, controller: requests.controller, onKey: onKey, onConnect: onConnect,
                            onCredit: onCredit
                        ) {
                            opened = .disclosure(requestId: request.id)
                        }
                    }
                    ForEach(waiting.questions) { BotQuestionCard(question: $0, controller: questions.controller) }
                    // also for what a redaction just made didn't reach
                    if let secrets, hasSecrets || secrets.reach != .init() {
                        BotPrivacyCard(
                            screen: secrets, runName: run.screen?.session?.name ?? "", controller: privacy.controller,
                            onPrivacy: onPrivacy
                        )
                        .id(secrets.run)
                    }
                    BotAttachedCards(runs: elsewhere, controller: attached.controller, onOpen: onAttached)
                    if room.isLow && 0 < asks {
                        VStack(alignment: .leading, spacing: 0) { under }
                    }
                    if hasTime {
                        BotRunDeadline(
                            agentId: pages.agentId, deadline: deadline, thread: thread, room: room, opened: $opened
                        )
                    }
                }
                // the edge of what stands under a card is seen
                .environment(\.kitCardRoom, room.cards - (hasMore ? KitSpace.l : 0))
                .padding(.top, KitSpace.s)
            }
        }
        .onAppear { isWaiting = 0 < asks }
        .onChange(of: 0 < asks) { isWaiting = $0 }
    }
}

/// Under the cards that say a device was offline when the person went on here. It
/// answers none of them.
private struct BotStopAsking: View {
    let stateId: String
    let onStop: () -> Void

    private var isFailed: Bool { stateId == SdkSidecarThreadStopAskingFailed }

    var body: some View {
        if !stateId.isEmpty, stateId != SdkSidecarThreadStopAskingStopped {
            VStack(alignment: .leading, spacing: 0) {
                if isFailed {
                    KitNote(text: BotRunWords.notTaken(""))
                }
                KitButton(
                    action: KitAction(label: sidecarText("bot_run_stop_asking_away"), run: onStop),
                    weight: .text,
                    isBusy: stateId == SdkSidecarThreadStopAskingAsking
                )
            }
            .kitOnChange(of: isFailed) { isFailed in
                if isFailed {
                    KitAnnouncement.say(BotRunWords.notTaken(""))
                }
            }
        }
    }
}

/// What stands over the composer, in its order: only what is of the session
/// shown, since each controller follows it a moment later.
struct BotRunWaiting {
    let approvals: [BotApprovalsScreen.Approval]
    let deliveries: [BotDeliveriesScreen.Delivery]
    /// approvals that this device can't make, which it says with where they can
    let elsewhere: [BotThreadApproval]
    let requests: [BotRequestsScreen.Request]
    let questions: [BotQuestionsScreen.Question]

    init(
        agentId: String,
        runId: String,
        thread: [BotThreadRow],
        approvals: BotApprovalsScreen?,
        deliveries: BotDeliveriesScreen?,
        requests: BotRequestsScreen?,
        questions: BotQuestionsScreen?
    ) {
        guard !agentId.isEmpty else {
            self.approvals = []
            self.deliveries = []
            elsewhere = []
            self.requests = []
            self.questions = []
            return
        }
        let asked = approvals?.agentId == agentId ? approvals?.approvals ?? [] : []
        let held = runId.isEmpty ? [] : (deliveries?.deliveries ?? []).filter { $0.runId == runId }
        self.approvals = asked
        self.deliveries = held
        let known = Set(asked.map(\.id) + held.map(\.id))
        elsewhere = thread.compactMap { row in
            guard case .approval(let approval) = row.part, !known.contains(approval.approvalId) else { return nil }
            return approval
        }
        // the page of the tiers stands over the session itself
        self.requests = (requests?.agentId == agentId ? requests?.requests ?? [] : [])
            .filter { $0.kindId != SdkSidecarRunRequestModelTiers }
        self.questions = (questions?.agentId == agentId ? questions?.questions ?? [] : []).filter(\.isOpen)
    }

    var count: Int {
        approvals.count + deliveries.count + elsewhere.count + requests.count + questions.count
    }
}

// MARK: its sheets

private struct BotRunOver: ViewModifier {
    @ObservedObject var pages: BotRunPages
    @ObservedObject var run: BotHolder<BotRunController>
    @ObservedObject var thread: BotHolder<BotThreadController>
    @ObservedObject var deadline: BotHolder<BotDeadlineController>
    @ObservedObject var requests: BotHolder<BotRequestsController>
    @ObservedObject var attached: BotHolder<BotAttachedController>
    let ways: BotRunWays
    @Binding var opened: BotRunOpened?

    private enum Sheet {
        case compact(BotRunScreen.Compact)
        case modelChange(BotRunScreen.ModelChange)
        case output(BotThreadScreen.Output)
        case disclosure(BotRequestsScreen.Request)
        case due(BotDeadlineScreen.Card)
        case details(BotRunScreen.Session, BotDeadlineScreen?)
        case next(BotRunScreen.Next)
        case send(BotAttachedScreen.Send)
        case tiers(requestId: String)

        var id: String {
            switch self {
            case .compact: return "compact"
            case .modelChange(let change): return "model \(change.toModel)"
            case .output(let output): return "output \(output.key)"
            case .disclosure(let request): return "disclosure \(request.id)"
            case .due(let card): return "due \(card.runId)"
            case .details(let session, _): return "details \(session.agentId)"
            case .next: return "next"
            case .send: return "send"
            case .tiers(let requestId): return "tiers \(requestId)"
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .sidecarSheet(sheet, id: \.id, onClose: close) { sheet in
                view(of: sheet)
            }
            .kitOnChange(of: pages.agentId) { _ in
                // it was the other session's
                opened = nil
            }
    }

    private var card: BotDeadlineScreen? {
        deadline.screen.flatMap { $0.agentId == pages.agentId && !$0.agentId.isEmpty ? $0 : nil }
    }

    private var sheet: Sheet? {
        if let compact = run.screen?.compact {
            return .compact(compact)
        }
        if let change = run.screen?.modelChange {
            return .modelChange(change)
        }
        if let output = thread.screen?.output {
            return .output(output)
        }
        if let send = attached.screen?.send, send.needsPerson {
            return .send(send)
        }
        if let screen = requests.screen, !pages.agentId.isEmpty, screen.agentId == pages.agentId,
           let request = screen.requests.first(where: { $0.kindId == SdkSidecarRunRequestModelTiers }) {
            return .tiers(requestId: request.id)
        }
        switch opened {
        case .disclosure(let requestId):
            return requests.screen
                .flatMap { $0.agentId == pages.agentId ? $0.requests.first { $0.id == requestId } : nil }
                .map { .disclosure($0) }
        case .due(let runId):
            return card?.card.flatMap { $0.runId == runId ? .due($0) : nil }
        case .details:
            guard let screen = run.screen else { return nil }
            return screen.session.map { .details($0, card) } ?? .next(screen.next)
        case nil:
            return nil
        }
    }

    private func close() {
        switch sheet {
        case .compact: run.controller?.closeCompact()
        case .modelChange: run.controller?.cancelModel()
        case .output: thread.controller?.closeOutput()
        case .send: attached.controller?.cancelSend()
        case .tiers(let requestId): requests.controller?.cancel(requestId)
        default: opened = nil
        }
    }

    @ViewBuilder
    private func view(of sheet: Sheet) -> some View {
        switch sheet {
        case .compact(let compact):
            BotCompactSheet(compact: compact) { run.controller?.compact(keeping: $0) }
        case .modelChange(let change):
            BotModelChangeSheet(change: change) { run.controller?.confirmModel(change.version) }
        case .output(let output):
            BotOutputSheet(output: output) { thread.controller?.readOutput(output.key, from: $0) }
        case .disclosure(let request):
            BotDisclosureSheet(request: request, controller: requests.controller)
        case .due(let card):
            BotDueSheet(dueAt: card.dueAt) { due in
                deadline.controller?.setDue(card, at: due)
                opened = nil
            }
        case .details(let session, let deadline):
            BotRunDetails(session: session, deadline: deadline, controller: self.deadline.controller)
        case .next(let next):
            BotNextSessionSheet(
                next: next,
                controller: run.controller,
                // the page that opens takes the sheet's place
                onFallback: { leave(ways.fallback) },
                onAmplifiers: { leave { ways.amplifiers("") } }
            )
        case .send(let send):
            BotAttachedSendSheet(send: send, controller: attached.controller)
        case .tiers(let requestId):
            // the run goes on by itself once the page is accepted
            ModelTiersSheet { requests.controller?.cancel(requestId) }
        }
    }

    private func leave(_ open: () -> Void) {
        opened = nil
        open()
    }
}

/// Opens the page that a typed command asked for, and tells the person that a
/// first result is ready.
private struct BotRunOpens: ViewModifier {
    @ObservedObject var run: BotHolder<BotRunController>
    /// whose files a file's words are looked for in, "" for the person's own
    let agentId: String
    let open: (BotRoute) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: run.screen?.open) { asked in
                guard let asked else { return }
                if let route = BotRunRoutes.route(asked, agentId: agentId) {
                    open(route)
                }
                run.controller?.screenOpened()
            }
            .onChange(of: run.screen?.firstPass) { first in
                guard let first else { return }
                BotFirstPassNotice.show()
                run.controller?.firstPassTold(first)
            }
    }
}

enum BotRunRoutes {
    /// The page that a typed command opens; nil for one of a newer core.
    static func route(_ asked: BotRunScreen.Open, agentId: String = "") -> BotRoute? {
        switch asked.id {
        case SdkSidecarBotCommandModel: return .models
        case SdkSidecarBotCommandOpen: return .sessions(query: asked.text)
        case SdkSidecarBotOpenFile: return .file(FileEditorTarget(words: asked.text, agentId: agentId, isExact: false))
        case SdkSidecarBotCommandSkills: return .skills
        case SdkSidecarBotCommandTemplates: return .templates
        default: return nil
        }
    }
}
