//
//  GoAppCards.swift
//  URnetwork
//
//  What the person decides about a Go app: what it asks while it runs, what a
//  file may use before it first does (DESIGN-UI T74), who may open what it
//  publishes (T75), what it may spend, and where else it runs (T77). A yes is
//  of what was shown whole, and waits for its end; a no never waits.
//

import SwiftUI
import URnetworkSdk

/// What a running Go app waits for: its name, then the thing, then the
/// answers. Two answers are a decision, and more are a row each.
struct GoAppQuestionCard: View {
    let screen: GoAppScreen
    let question: GoAppScreen.Question
    let controller: GoAppController?
    let links: GoAppLinks
    /// for whom and how long is chosen before a yes
    let onPublish: () -> Void

    private var isEnabled: Bool { question.canAnswer && !screen.isMaking }

    /// The answers that allow something, the widest first.
    var allows: [String] { question.accessIds.filter { $0 != SdkSidecarGoAppAccessDeny } }

    var body: some View {
        let title = GoAppWords.asks(screen.name, question)
        let message = GoAppWords.about(question)
        if !question.approvalId.isEmpty {
            KitAttention(
                title: title, message: message,
                actions: [KitAction(label: sidecarText("bot_thr_review"), run: links.approvals)]
            )
        } else if question.isPublish {
            KitAttention(
                title: title, message: message,
                actions: [
                    KitAction(label: sidecarText("bot_thr_review"), isEnabled: isEnabled, run: onPublish),
                    answer(SdkSidecarGoAppAccessDeny, label: sidecarText("go_app_dont_publish")),
                ]
            )
        } else if allows.count == 1 {
            KitAttention(
                title: title, message: message, actions: [answer(allows[0])], refuse: answer(SdkSidecarGoAppAccessDeny)
            )
        } else {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitAttention(title: title, message: message, actions: [])
                KitGroup {
                    ForEach(allows + [SdkSidecarGoAppAccessDeny], id: \.self) { accessId in
                        KitRow(
                            title: GoAppWords.access(accessId), end: isAnswering ? .none : .go(), isEnabled: isEnabled,
                            isWhole: true
                        ) { controller?.answer(question, accessId) }
                    }
                }
            }
        }
    }

    private var isAnswering: Bool { screen.isAnswering(question) }

    private func answer(_ accessId: String, label: String? = nil) -> KitAction {
        KitAction(label: label ?? GoAppWords.access(accessId), isEnabled: isEnabled) {
            controller?.answer(question, accessId)
        }
    }
}

extension GoAppScreen {
    func isAnswering(_ question: Question) -> Bool {
        makingId == SdkSidecarGoAppDoAnswer && makingKey == question.id
    }

    /// Why the act that a sheet offers wasn't done.
    func problem(of doId: String) -> Problem? { problem?.doId == doId ? problem : nil }
}

// MARK: the sheets

/// The sheets over a Go app's pages, one at a time: the two that the
/// controller holds open, then the two that the person opened here.
struct GoAppSheets: ViewModifier {
    enum Sheet: Hashable {
        /// a review, by its digest
        case review(String)
        case places
        case publish(String)
        case budget
    }

    /// closed here, and not yet by the controller
    @State private var closed: Sheet?

    let screen: GoAppScreen?
    let controller: GoAppController?
    let links: GoAppLinks
    var publishingId: Binding<String> = .constant("")
    var isBudgeting: Binding<Bool> = .constant(false)

    private var sheet: Sheet? {
        guard let screen else { return nil }
        return Self.sheet(of: screen, publishingId: publishingId.wrappedValue, isBudgeting: isBudgeting.wrappedValue)
    }

    func body(content: Content) -> some View {
        let sheet = sheet
        content
            .signedInSheet(isPresented: Binding(
                get: { sheet != nil && sheet != closed },
                set: {
                    if !$0, let sheet {
                        close(sheet)
                    }
                }
            )) {
                if let screen, let sheet {
                    draw(sheet, screen)
                }
            }
            // the same one can open again once it was gone
            .onChange(of: sheet) {
                if $0 != closed {
                    closed = nil
                }
            }
    }

    static func sheet(of screen: GoAppScreen, publishingId: String, isBudgeting: Bool) -> Sheet? {
        if let review = screen.review {
            return .review(review.digest)
        }
        if screen.places != nil {
            return .places
        }
        // one that was answered elsewhere, or is with the approvals, is gone
        if publishing(publishingId, in: screen) != nil {
            return .publish(publishingId)
        }
        return isBudgeting ? .budget : nil
    }

    private static func publishing(_ id: String, in screen: GoAppScreen) -> GoAppScreen.Question? {
        screen.questions.first { $0.id == id && $0.isPublish && $0.approvalId.isEmpty }
    }

    private func close(_ sheet: Sheet) {
        switch sheet {
        case .review:
            closed = sheet
            controller?.cancelRun()
        case .places:
            closed = sheet
            controller?.openPlaces(false)
        case .publish: publishingId.wrappedValue = ""
        case .budget: isBudgeting.wrappedValue = false
        }
    }

    @ViewBuilder
    private func draw(_ sheet: Sheet, _ screen: GoAppScreen) -> some View {
        switch sheet {
        case .review:
            if let review = screen.review {
                GoAppReviewSheet(screen: screen, review: review, controller: controller) { close(sheet) }
            }
        case .places:
            if let places = screen.places {
                GoAppPlacesSheet(screen: screen, places: places, controller: controller) {
                    close(sheet)
                    links.moveStorage()
                }
            }
        case .publish(let id):
            if let question = Self.publishing(id, in: screen) {
                GoAppPublishSheet(screen: screen, question: question, controller: controller) { close(sheet) }
            }
        case .budget:
            GoAppBudgetSheet(screen: screen, controller: controller) { close(sheet) }
        }
    }
}

/// Why what a sheet offers wasn't done, over its buttons.
private struct GoAppSheetProblem: View {
    let problem: GoAppScreen.Problem?

    var body: some View {
        if let words = GoAppWords.problem(problem) {
            KitNote(text: words, tone: .danger)
                .onAppear { KitAnnouncement.say(words) }
        }
    }
}

// MARK: T75

/// Who may open the address and for how long, and what follows from it over
/// the button that says yes.
struct GoAppPublishSheet: View {
    let screen: GoAppScreen
    let question: GoAppScreen.Question
    let controller: GoAppController?
    let onClose: () -> Void

    var body: some View {
        let isBusy = screen.isAnswering(question)
        KitSheet(
            heading: sidecarText("go_app_publish_title", sidecarAddress(question.host)), request: Self.asked(question)
        ) {
            if !question.deviceName.isEmpty {
                KitPageNote(sidecarText("go_app_asks_on", sidecarName(question.deviceName)))
            }
            KitSection(title: sidecarText("go_app_publish_who")) {
                KitChoice(
                    label: sidecarText("go_app_publish_who"),
                    options: question.audienceIds.map {
                        KitOption(id: $0, label: GoAppWords.audience($0), isEnabled: !isBusy)
                    },
                    selected: question.audienceId
                ) { controller?.set(question, audienceId: $0, durationMillis: question.durationMillis) }
            }
            KitSection(title: sidecarText("go_app_publish_long")) {
                KitChoice(
                    label: sidecarText("go_app_publish_long"),
                    options: question.durationsMillis.map {
                        KitOption(id: $0, label: BotWorkWords.duration(seconds: $0 / 1000), isEnabled: !isBusy)
                    },
                    selected: question.durationMillis
                ) { controller?.set(question, audienceId: question.audienceId, durationMillis: $0) }
            }
            KitPageNote(question.endsWithApp ? sidecarText("go_app_ends_with_app") : nil)
            if question.canRunOn {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("go_app_run_on"), end: .go()) {
                            onClose()
                            controller?.openPlaces(true)
                        }
                    }
                }
            }
            if question.isForStrangers {
                KitSection {
                    KitNote(text: sidecarText("go_app_strangers"), tone: .caution)
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                GoAppSheetProblem(problem: screen.problem(of: SdkSidecarGoAppDoAnswer))
                KitButtonPair(
                    secondary: KitAction(
                        label: sidecarText("go_app_dont_publish"), isEnabled: question.canAnswer && !isBusy
                    ) {
                        onClose()
                        controller?.answer(question, SdkSidecarGoAppAccessDeny)
                    },
                    primary: agree,
                    isBusy: isBusy
                )
            }
        }
    }

    var agree: KitAction {
        KitAction(label: sidecarText("go_app_publish"), isEnabled: question.canAnswer, needsAll: true) {
            controller?.publish(question)
        }
    }

    /// All that the yes is about: another choice is another request.
    static func asked(_ question: GoAppScreen.Question) -> AnyHashable {
        AnyHashable([
            question.digest, question.host, question.deviceName, question.audienceId, "\(question.durationMillis)",
            "\(question.isForStrangers)", "\(question.endsWithApp)",
        ])
    }
}

// MARK: what it may spend

/// What it may spend in a day. An empty field is nothing. The sheet closes
/// once the amount is the core's, and stays with the reason where it isn't.
private struct GoAppBudgetSheet: View {
    @State private var usd: String
    @State private var isSent = false

    let screen: GoAppScreen
    let controller: GoAppController?
    let onClose: () -> Void

    init(screen: GoAppScreen, controller: GoAppController?, onClose: @escaping () -> Void) {
        self.screen = screen
        self.controller = controller
        self.onClose = onClose
        _usd = State(initialValue: screen.dayBudgetUsd)
    }

    private var isBusy: Bool { screen.makingId == SdkSidecarGoAppDoBudget }

    var body: some View {
        let problem = screen.problem(of: SdkSidecarGoAppDoBudget)
        KitSheet(heading: sidecarText("overrun_daily")) {
            KitPageNote(sidecarText("go_app_budget_body", sidecarName(screen.name)))
            BotFormField(
                label: sidecarText("go_app_budget_field"), value: usd, kind: .amount,
                note: problem?.errorId == SdkSidecarGoAppErrorAmount ? sidecarText("go_app_budget_bad") : nil
            ) { usd = $0 }
                .padding(.top, KitSpace.gap(.block))
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                GoAppSheetProblem(problem: problem)
                KitButton(
                    action: KitAction(label: String(localized: "Save"), isEnabled: !screen.isMaking) {
                        isSent = true
                        controller?.setDayBudget(usd)
                    },
                    weight: .primary, isFullWidth: true, isBusy: isBusy
                )
            }
        }
        // each answer, also the same amount again or the same reason
        .kitOnChange(of: screen.version) { _ in
            guard isSent, !isBusy else { return }
            if screen.problem(of: SdkSidecarGoAppDoBudget) != nil {
                isSent = false
            } else {
                onClose()
            }
        }
    }
}

// MARK: T74

/// What the file is able to use at all, and after a rebuild what changed and
/// what of the permissions before it may stay.
struct GoAppReviewSheet: View {
    let screen: GoAppScreen
    let review: GoAppScreen.Review
    let controller: GoAppController?
    let onClose: () -> Void

    var body: some View {
        let isBusy = screen.makingId == SdkSidecarGoAppDoRun
        KitSheet(
            heading: sidecarText("go_app_run_title", sidecarName(screen.name)), request: AnyHashable(review.digest)
        ) {
            GoAppReviewParts(screen: screen, review: review, controller: controller)
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                GoAppSheetProblem(problem: screen.problem(of: SdkSidecarGoAppDoRun))
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isBusy, run: onClose),
                    primary: agree,
                    isBusy: isBusy
                )
            }
        }
    }

    var agree: KitAction {
        KitAction(label: sidecarText("programs_run"), needsAll: true) { controller?.confirmRun(review) }
    }
}

/// What the person says yes to with a run of a file that never ran.
private struct GoAppReviewParts: View {
    let screen: GoAppScreen
    let review: GoAppScreen.Review
    let controller: GoAppController?

    var body: some View {
        if !review.agentName.isEmpty {
            KitSection {
                KitNote(text: sidecarText("go_app_agent_built", sidecarName(review.agentName)), tone: .caution)
            }
        }
        KitSection(
            title: sidecarText("go_app_may"), note: review.needsBudget ? sidecarText("go_app_needs_budget") : nil
        ) {
            KitGroup {
                if review.areas.isEmpty {
                    KitRow(title: sidecarText("go_app_may_nothing"), isWhole: true)
                }
                ForEach(Array(review.areas.enumerated()), id: \.offset) { _, area in
                    KitRow(title: GoAppWords.area(area), isWhole: true)
                }
            }
        }
        if !review.changes.isEmpty {
            KitSection(title: sidecarText("go_app_changes")) {
                KitRows(rows: review.changes, content: change)
            }
        }
        if !review.permissions.isEmpty {
            KitSection(title: sidecarText("go_app_allowed_before")) {
                KitNote(text: sidecarText("go_app_allowed_before_body"))
                    .padding(.bottom, KitSpace.m)
                KitRows(rows: review.permissions) { permission in
                    KitRow(
                        title: GoAppWords.title(permission), supporting: GoAppWords.allows(permission),
                        end: .toggle(isOn: permission.isKept) { controller?.keep(permission, $0) },
                        isEnabled: !screen.isMaking
                    )
                }
            }
        }
    }

    /// A file of the source that changed, and its lines once it is opened.
    private func change(_ change: GoAppScreen.Change) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            KitRow(title: change.path, supporting: GoAppWords.changed(change), end: .go()) {
                controller?.open(change, change.lines == nil)
            }
            if let lines = change.lines {
                BotDiffText(lines: lines)
            }
        }
    }
}

// MARK: T77

/// The person's computers that run ur, and their enclaves. One yes covers the
/// run there and its addresses.
struct GoAppPlacesSheet: View {
    let screen: GoAppScreen
    let places: GoAppScreen.Places
    let controller: GoAppController?
    let onMoveStorage: () -> Void

    var body: some View {
        KitSheet(heading: GoAppWords.runOn(runsHere: places.runsHere), request: Self.asked(places)) {
            KitSection {
                KitRead(
                    shown: places.shown,
                    words: .page(empty: sidecarText("go_app_run_on_none"), failed: sidecarText("go_app_run_on_failed")),
                    skeletonCount: 3, isInCard: true, onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: places.places, content: place)
                }
            }
            if !places.places.isEmpty, !places.hosts.isEmpty {
                KitPageNote(sidecarText("go_app_run_on_hosts", GoAppWords.names(places.hosts.map(sidecarAddress))))
            }
            if places.isDataHere, let picked = places.picked {
                KitPageNote(sidecarText("go_app_data_here", sidecarName(picked.name)))
                // an iPhone can't move its storage
                if places.canMoveData {
                    KitButton(action: KitAction(label: sidecarText("storage_move_title"), run: onMoveStorage), weight: .text)
                }
            }
            // the one yes covers a file that never ran, too
            if let review = places.review {
                GoAppReviewParts(screen: screen, review: review, controller: controller)
            }
        } foot: {
            if !places.places.isEmpty {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    GoAppSheetProblem(problem: screen.problem(of: SdkSidecarGoAppDoRunOn))
                    KitButton(action: agree, weight: .primary, isFullWidth: true, isBusy: screen.isStarting)
                }
            }
        }
    }

    var agree: KitAction {
        KitAction(
            label: places.picked.map { sidecarText("go_app_run_on_start", sidecarName($0.name)) }
                ?? GoAppWords.runOn(runsHere: places.runsHere),
            isEnabled: places.canRunOn && places.picked != nil, needsAll: true
        ) {
            if let picked = places.picked {
                controller?.run(on: picked, of: places)
            }
        }
    }

    /// Another device is another request, and so is what it asks for.
    static func asked(_ places: GoAppScreen.Places) -> AnyHashable {
        AnyHashable([places.digest, places.picked?.id ?? "", places.review?.digest ?? ""])
    }

    private func place(_ place: GoAppScreen.Place) -> some View {
        KitRow(
            title: place.name,
            supporting: KitRules.facts([
                place.isEnclave ? sidecarText("programs_place_enclave") : nil,
                place.isRunning ? sidecarText("go_app_runs_there") : nil,
            ]),
            end: !place.isOnline
                ? .status(.offline, sidecarText("program_status_offline"))
                : place.isRunning ? .none : .choice(isChosen: place.isPicked),
            isEnabled: place.canPick && !screen.isStarting,
            isWhole: true
        ) { controller?.pick(place) }
    }
}
