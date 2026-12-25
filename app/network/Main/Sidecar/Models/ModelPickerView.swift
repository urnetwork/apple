//
//  ModelPickerView.swift
//  URnetwork
//
//  The models for a type of task (DESIGN-UI T4): what is recommended, every
//  model by who sees the work, each with how much finished work it gives for
//  its money and time, and what keeps one from being picked. A combination
//  (T48) stands beside the list where there is room.
//

import SwiftUI
import URnetworkSdk

/// Where the picker leads besides its own pages, nil for a way it doesn't
/// have where it is.
struct ModelPickerLinks {
    /// Settings > Models (T49)
    var settings: (() -> Void)?
    /// to connect a plan (A6), and a Google AI plan (T61)
    var plans: (() -> Void)?
    /// the person's computers, one of which can run the work (T2)
    var computers: (() -> Void)?
    var google: (() -> Void)?
    /// who can read the work, with a switch for each tier (T86)
    var tiers: (() -> Void)?
    /// the providers (T60)
    var providers: (() -> Void)?
    /// one of the person's provider keys (A8), "" for all of them
    var key: ((_ keyId: String) -> Void)?
    /// it may give a task to a harness that the person left open (T19)
    var canSendToSessions = false
}

struct ModelPickerView: View {
    let target: ModelPickerTarget
    var links = ModelPickerLinks()
    /// Once a program's pick is saved or the caller's model chosen, with its
    /// name. The person's own pick keeps the page.
    var onDone: (String) -> Void = { _ in }

    @State private var isDone = false

    var body: some View {
        SidecarDetailScreen(
            open: { [target] in ModelPickerController($0, target: target) },
            detailId: { $0.combination?.row.id },
            onCloseDetail: { $0.closeCombination() }
        ) { screen, controller in
            ModelPickerList(screen: screen ?? ModelPickerScreen(), controller: controller, links: links)
                .modifier(asking(screen, controller, isOpen: screen?.combination == nil))
        } detail: { screen, controller in
            if let combination = screen.combination {
                ModelCombinationPage(screen: screen, combination: combination, controller: controller)
                    .modifier(asking(screen, controller, isOpen: true))
            }
        }
        // a picker for something else is another one
        .environment(\.sidecarPages, nil)
    }

    private func asking(
        _ screen: ModelPickerScreen?, _ controller: ModelPickerController?, isOpen: Bool
    ) -> ModelPickerAsking {
        ModelPickerAsking(screen: screen, controller: controller, isOpen: isOpen) { chosen in
            guard !isDone else { return }
            isDone = true
            onDone(chosen)
        }
    }
}

/// The question of a pick over the list or the combination it was made on,
/// and the end of a picker that has nothing left to ask.
private struct ModelPickerAsking: ViewModifier {
    let screen: ModelPickerScreen?
    let controller: ModelPickerController?
    let isOpen: Bool
    let onDone: (String) -> Void

    func body(content: Content) -> some View {
        content
            .sidecarSheet(isOpen ? screen?.review : nil, id: \.key, onClose: { controller?.cancelPick() }) { review in
                ModelReviewSheet(review: review, taskId: screen?.taskId ?? "", controller: controller)
            }
            .kitOnChange(of: screen?.isDone == true) { isDone in
                if isDone {
                    onDone(screen?.chosen ?? "")
                }
            }
    }
}

private struct ModelPickerList: View {
    let screen: ModelPickerScreen
    let controller: ModelPickerController?
    let links: ModelPickerLinks

    @State private var query = ""
    @State private var showsMethod = false
    /// the open harness that a task is written for
    @State private var offer: Offer?

    private struct Offer: Identifiable {
        let id: String
    }

    var body: some View {
        KitScreen(
            title: sidecarText("models_title"),
            action: links.settings.map {
                KitAction(label: String(localized: "Settings"), systemImage: "gearshape", run: $0)
            }
        ) {
            if let none = screen.none {
                ModelPickerErrors(screen: screen, controller: controller)
                self.none(none)
            } else {
                listed
            }
        }
        .modifier(ModelTagsPresenting(isShown: $showsMethod, screen: screen))
        .signedInSheet(isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } })) {
            if let offer {
                BotAttachedTask(offerId: offer.id) { self.offer = nil }
            }
        }
        .onChange(of: query) { controller?.setQuery($0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            // another controller begins without what was looked for
            if !query.isEmpty {
                controller?.setQuery(query)
            }
        }
    }

    /// In the list's place: why the person has no model, and what gives them
    /// one.
    @ViewBuilder
    private func none(_ none: ModelNone) -> some View {
        KitSection {
            KitMessage(text: ModelNoneWords.why(none.whyId), isInCard: true)
        }
        let ways = none.ways.filter { $0.id == SdkSidecarNoModelWayDownload || page(of: $0) != nil }
        if !ways.isEmpty {
            KitSection(title: sidecarText("model_none_ways")) {
                KitRows(rows: ways) { way in
                    if let page = page(of: way) {
                        ModelNoneRow(way: way, onOpen: page)
                    } else if let row = row(of: way), let file = row.file, Self.working.contains(file.stateId) {
                        // under way, or it failed: its file says which
                        ModelFileRow(row: row, file: file, controller: controller)
                    } else {
                        ModelNoneRow(way: way, act: KitAction(
                            label: way.isStarted ? sidecarText("models_pull_resume") : sidecarText("models_pull")
                        ) { controller?.download(way) })
                    }
                }
            }
        }
    }

    private static let working = [
        SdkSidecarModelFileDownloading, SdkSidecarModelFileRemoving, SdkSidecarModelFileFailed,
    ]

    private func row(of way: ModelNone.Way) -> ModelPickerScreen.Row? {
        (screen.recommended + screen.rows.rows).first { $0.id == way.modelId }
    }

    /// The page a way leads to, nil for one that is done here or isn't here.
    private func page(of way: ModelNone.Way) -> (() -> Void)? {
        switch way.id {
        case SdkSidecarNoModelWayPlans: return links.plans
        case SdkSidecarNoModelWayComputer: return links.computers
        default: return nil
        }
    }

    @ViewBuilder
    private var listed: some View {
        if screen.isRunning {
            KitSection {
                KitFilters(
                    options: ModelWords.tasks.map { KitOption(id: $0, label: ModelWords.task($0)) },
                    selected: [screen.taskId],
                    onToggle: { controller?.setTask($0) }
                )
            }
        }
        ModelPickerErrors(screen: screen, controller: controller)
        KitRead(
            shown: screen.shown,
            words: .page(
                empty: sidecarText("bot_run_models_empty"),
                failed: sidecarText("models_unread")
            ),
            skeletonCount: 6,
            onRetry: { controller?.refresh() }
        ) {}
            .padding(.top, KitSpace.gap(.block))
        if screen.shown.body == .content {
            models
        }
        if screen.isRunning, screen.shown.body != .skeleton {
            options
        }
    }

    @ViewBuilder
    private var models: some View {
        if !screen.recommended.isEmpty {
            KitSection(
                title: sidecarText("picker_recommended", ModelWords.task(screen.taskId)),
                note: screen.baseline.isEmpty ? nil : screen.baseline
            ) {
                KitRows(rows: screen.recommended) { row($0, saysWhy: true) }
            }
        }
        if 12 < (screen.rows.edges.totalCount ?? 0) || !query.isEmpty {
            KitSection {
                KitSearch(text: $query, label: sidecarText("burner_search_title"))
            }
        }
        list
        BurnerMore(edges: screen.rows.edges, count: screen.rows.rows.count, failed: sidecarText("models_unread")) {
            controller?.loadOlder()
        }
        if !screen.localNoneId.isEmpty, query.isEmpty {
            KitNote(text: ModelWords.localNone(screen.localNoneId))
        }
        if let off = ModelTierWords.offCount(screen.tiersOffCount) {
            KitSection {
                KitGroup {
                    KitRow(title: off, end: links.tiers == nil ? .none : .go(), action: links.tiers)
                }
            }
        }
        if screen.canConnectGoogle, let google = links.google {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("google_plan_title"),
                        end: .act(KitAction(label: sidecarText("plans_connect"), run: google))
                    )
                }
            }
        }
        if let key = links.key {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("provider_keys_add"), end: .go()) { key("") }
                }
            }
        }
        if !screen.searches.isEmpty {
            KitSection(title: sidecarText("compute_service_web_search")) {
                KitRows(rows: screen.searches) { search in
                    KitRow(
                        title: search.providerName,
                        supporting: search.disclosure.isEmpty ? nil : search.disclosure,
                        end: ModelWords.searchPrice(usd: search.usdPerSearch).map { .value($0) } ?? .none,
                        pill: ModelTierWords.pill(search.tierId)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        let groups = groups
        if screen.query.isEmpty {
            KitFolds(
                groups: groups,
                totalCount: screen.rows.edges.totalCount ?? screen.rows.rows.count,
                selectedId: screen.combination?.row.id ?? screen.rows.rows.first(where: \.isPicked)?.id
            ) { row($0) }
        } else if groups.isEmpty {
            KitSection {
                KitMessage(text: sidecarText("picker_none"), isInCard: true)
            }
        } else {
            // what was searched for is never under a fold
            ForEach(groups) { group in
                KitSection(title: group.title) {
                    KitRows(rows: group.rows) { row($0) }
                }
            }
        }
    }

    /// The groups in the order they come, with what is in each.
    private var groups: [KitFoldGroup<ModelPickerScreen.Row>] {
        var ids: [String] = []
        var rows: [String: [ModelPickerScreen.Row]] = [:]
        for row in screen.rows.rows {
            if rows[row.groupId] == nil {
                ids.append(row.groupId)
            }
            rows[row.groupId, default: []].append(row)
        }
        return ids.map { KitFoldGroup(id: $0, title: ModelWords.group($0), rows: rows[$0] ?? []) }
    }

    private func row(_ row: ModelPickerScreen.Row, saysWhy: Bool = false) -> some View {
        ModelPickerRow(
            row: row, saysWhy: saysWhy, controller: controller, links: links, onOffer: { offer = Offer(id: $0) }
        )
    }

    /// What the list holds, and how its tags are made.
    private var options: some View {
        KitSection {
            KitGroup {
                if screen.showsAll || screen.hiddenCount != 0 {
                    KitRow(
                        title: sidecarText("bot_agents_show_all"),
                        supporting: screen.showsAll ? nil : sidecarText("picker_hidden", screen.hiddenCount),
                        end: .toggle(isOn: screen.showsAll) { controller?.setShowsAll($0) }
                    )
                }
                KitRow(title: sidecarText("picker_method"), end: .go()) { showsMethod = true }
            }
        }
    }
}

/// A model: a tap picks it, its tag opens what the tag says, and what keeps it
/// from being picked is said with what helps.
private struct ModelPickerRow: View {
    @Environment(\.sidecarBesideId) private var besideId

    let row: ModelPickerScreen.Row
    let saysWhy: Bool
    let controller: ModelPickerController?
    let links: ModelPickerLinks
    let onOffer: (_ offerId: String) -> Void

    var body: some View {
        if let session = row.session {
            sessionRow(session)
        } else {
            VStack(spacing: 0) {
                if row.isPicked {
                    model {
                        Image(systemName: "checkmark")
                            .foregroundColor(ThemePalette.accentMarkColor)
                            .frame(width: KitSpace.icon, height: KitSpace.icon)
                    }
                    .accessibilityAddTraits(.isSelected)
                } else {
                    model { EmptyView() }
                }
                if row.isTagOpen, !row.tag.detail.isEmpty {
                    KitRow(title: row.tag.detail, end: .go(), isWhole: true) { controller?.openCombination(row) }
                }
                if let file = row.file, file.stateId != SdkSidecarModelFileWhole {
                    ModelFileRow(row: row, file: file, controller: controller)
                }
            }
        }
    }

    private func model<Leading: View>(@ViewBuilder _ leading: () -> Leading) -> some View {
        let fix = fix
        return KitRow(
            title: row.name,
            supporting: ModelWords.supporting(row, saysWhy: saysWhy),
            end: fix.map { .act($0) } ?? (row.canPick ? .act(tag) : .none),
            isSelected: row.id == besideId,
            isEnabled: row.canPick || fix != nil,
            isWhole: true,
            pill: ModelTierWords.pill(row.tierId),
            action: row.canPick ? { controller?.pick(row) } : nil,
            leading: leading
        )
    }

    private var tag: KitAction {
        KitAction(label: ModelWords.tag(row.tag)) {
            if row.tag.detail.isEmpty {
                controller?.openCombination(row)
            } else {
                controller?.toggleDetail(row)
            }
        }
    }

    /// What helps with a row that can't be picked, nil for nothing here.
    private var fix: KitAction? {
        switch row.fixId {
        case SdkSidecarModelFixProviders:
            return links.providers.map { KitAction(label: sidecarText("overrun_title"), run: $0) }
        case SdkSidecarModelFixPlans:
            return links.plans.map { KitAction(label: sidecarText("plans_connect"), run: $0) }
        case SdkSidecarModelFixGoogle:
            return links.google.map { KitAction(label: sidecarText("plans_connect"), run: $0) }
        case SdkSidecarModelFixKey:
            return links.key.map { open in
                KitAction(label: sidecarText("migration_bar_open")) { open(row.providerId) }
            }
        default:
            return nil
        }
    }

    /// A harness left open, whose task has a page of its own. One that can't
    /// take a task says why.
    private func sessionRow(_ session: ModelPickerScreen.Session) -> some View {
        let canSend = links.canSendToSessions && !session.offerId.isEmpty
        return KitRow(
            title: row.name,
            supporting: KitRules.facts([
                ModelWords.session(session),
                session.harness,
                session.device,
                session.effort,
                session.permission,
                session.path.isEmpty ? nil : sidecarAddress(session.path),
                sidecarText("models_unsigned"),
            ]),
            end: canSend ? .go() : .none,
            isEnabled: canSend,
            isWhole: true,
            pill: ModelTierWords.pill(row.tierId),
            action: canSend ? { onOffer(session.offerId) } : nil
        )
    }
}

/// The file of a model of this device: what it takes, how far its download
/// is, and the one thing to do about it.
struct ModelFileRow: View {
    let row: ModelPickerScreen.Row
    let file: ModelPickerScreen.File
    let controller: ModelPickerController?

    var body: some View {
        let facts = ModelWords.file(file)
        switch file.stateId {
        case SdkSidecarModelFileDownloading:
            KitRow(
                title: file.percent.map { sidecarText("models_downloading_percent", $0) }
                    ?? sidecarText("models_downloading"),
                supporting: facts,
                end: .busy
            )
        case SdkSidecarModelFileRemoving:
            KitRow(title: facts ?? row.name, end: .busy, isWhole: true)
        default:
            KitRow(
                title: facts ?? row.name,
                supporting: state,
                end: .act(KitAction(
                    label: file.stateId == SdkSidecarModelFilePart
                        ? sidecarText("models_pull_resume") : sidecarText("models_pull")
                ) { controller?.download(row) }),
                isWhole: true
            )
        }
    }

    private var state: String? {
        switch file.stateId {
        case SdkSidecarModelFileFailed: return ModelWords.fileError(file.errorId)
        case SdkSidecarModelFilePart: return sidecarText("models_part")
        default: return nil
        }
    }
}

/// Why no model may run, and why the last act wasn't done until the person has
/// read it.
struct ModelPickerErrors: View {
    let screen: ModelPickerScreen
    let controller: ModelPickerController?

    var body: some View {
        if screen.isUnreadable {
            KitSection {
                KitMessage(text: sidecarText("models_unreadable"), isInCard: true)
            }
        }
        if !screen.errorId.isEmpty {
            ModelFailure(actId: screen.errorActId, errorId: screen.errorId) { controller?.clearError() }
        }
    }
}

/// Why a change wasn't made, until the person has read it.
struct ModelFailure: View {
    let actId: String
    let errorId: String
    let onRead: () -> Void

    var body: some View {
        let words = ModelWords.error(actId: actId, errorId: errorId)
        KitSection {
            KitMessage(
                text: words,
                action: KitAction(label: String(localized: "Got it"), run: onRead),
                isInCard: true
            )
            .onAppear { KitAnnouncement.say(words) }
        }
    }
}

/// What a pick's companies are told, before the pick is saved.
private struct ModelReviewSheet: View {
    let review: ModelPickerScreen.Review
    let taskId: String
    let controller: ModelPickerController?

    var body: some View {
        KitSheet(heading: review.name, request: AnyHashable([review.key, review.revision])) {
            if review.isChanged {
                KitSection {
                    KitMessage(text: sidecarText("models_changed"), isInCard: true)
                }
            }
            if let pill = ModelTierWords.pill(review.tierId) {
                KitPillLine(words: review.price, pill: pill)
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.top, KitSpace.gap(.block))
            } else {
                KitPageNote(KitRules.facts([review.price, review.privacy]))
            }
            KitSection {
                KitGroup {
                    ForEach(Array(review.members.enumerated()), id: \.offset) { _, member in
                        KitRow(
                            title: member.name, supporting: ModelWords.member(member), isWhole: true,
                            pill: ModelTierWords.pill(member.tierId)
                        )
                    }
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancelPick() },
                primary: KitAction(
                    label: sidecarText("picker_use_for", ModelWords.task(taskId)), isEnabled: controller != nil,
                    needsAll: true
                ) { controller?.confirmPick(review) }
            )
        }
    }
}
