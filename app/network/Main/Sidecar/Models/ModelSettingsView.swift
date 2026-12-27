//
//  ModelSettingsView.swift
//  URnetwork
//
//  Settings > Models (DESIGN-UI T49): what each type of task runs on, and the
//  rules for all of them. Where models may run, which are allowed and how
//  their calls leave stand beside it where there is room.
//

import SwiftUI
import URnetworkSdk

/// Where Settings > Models leads.
struct ModelSettingsLinks {
    /// T4 for a type of task
    let picker: (_ taskId: String) -> Void
    /// who can read the work, with a switch for each tier (T86)
    let tiers: () -> Void
    /// the person's own plans (A6)
    var plans: (() -> Void)?
    /// who reviews what every agent sends (T69)
    let reviewer: () -> Void
    /// the settings that solve more for less, model by model
    let tuning: () -> Void
}

struct ModelSettingsView: View {
    /// opened at how calls leave
    var exits: ModelExitsAt?
    let links: ModelSettingsLinks

    /// what the page opens by itself, beside what the controller opens
    private static let places = "places"

    var body: some View {
        SidecarDetailScreen(
            open: { [exits] in ModelSettingsController($0, exits: exits) },
            detailId: { screen, openKey in
                if screen.exitsPage != nil {
                    return "exits"
                }
                if screen.allowing != nil {
                    return "allowed"
                }
                return screen.residency == nil ? nil : openKey
            },
            onCloseDetail: { $0.closeDetail() }
        ) { screen, controller, open in
            ModelSettingsList(
                screen: screen ?? ModelSettingsScreen(),
                controller: controller,
                links: links,
                openPlaces: {
                    controller?.closeDetail()
                    open(Self.places)
                }
            )
        } detail: { screen, _, controller in
            if let page = screen.exitsPage {
                ModelExitsPage(screen: screen, page: page, controller: controller)
            } else if let allowing = screen.allowing {
                ModelAllowedPage(screen: screen, page: allowing, controller: controller)
            } else if let residency = screen.residency {
                ModelPlacesPage(screen: screen, residency: residency, controller: controller)
            }
        }
        // opened at a page of it, it is another one
        .environment(\.sidecarPages, nil)
    }
}

private struct ModelSettingsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ModelSettingsScreen
    let controller: ModelSettingsController?
    let links: ModelSettingsLinks
    let openPlaces: () -> Void

    @State private var isChoosingDefault = false

    var body: some View {
        KitScreen(title: sidecarText("models_title")) {
            ModelSettingsErrors(screen: screen, controller: controller)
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
            if screen.shown.body == .content, !screen.isUnreadable {
                KitSection(title: sidecarText("models_picks_title")) {
                    KitRows(rows: screen.picks) { pick in
                        KitRow(
                            title: ModelWords.task(pick.taskId),
                            supporting: ModelSettingsWords.pick(pick),
                            end: .go(),
                            pill: ModelTierWords.pill(pick.tierId)
                        ) { links.picker(pick.taskId) }
                    }
                }
                if let model = screen.defaultModel {
                    KitSection {
                        KitGroup { defaultModel(model) }
                    }
                }
                KitSection {
                    KitGroup { rules }
                }
                if let cache = screen.cache {
                    ModelCacheSection(cache: cache, canChange: screen.canChange, controller: controller)
                }
                if !screen.searchEngines.isEmpty {
                    KitSection(title: sidecarText("models_search_engine")) {
                        KitChoice(
                            label: sidecarText("models_search_engine"),
                            options: ModelSearchEngineWords.options(screen),
                            selected: screen.searchEngineId,
                            onSelect: { controller?.setSearchEngine($0) }
                        )
                    }
                }
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("tuning_title"), end: .go(), action: links.tuning)
                        if let plans = links.plans {
                            KitRow(title: sidecarText("account_plans"), end: .go(), action: plans)
                        }
                        KitRow(title: sidecarText("picker_reset"), isEnabled: screen.canChange) {
                            controller?.openReset()
                        }
                    }
                }
            }
        }
        .sidecarSheet(screen.reset, id: { _ in "reset" }, onClose: { controller?.cancelReset() }) {
            ModelResetSheet(reset: $0, failure: ModelResetSheet.failure(in: screen), controller: controller)
        }
        .signedInSheet(isPresented: $isChoosingDefault) {
            BotModelChoiceSheet(pick: screen.defaultModel?.key ?? "", onCancel: { isChoosingDefault = false }) { model in
                isChoosingDefault = false
                controller?.setDefault(model, effort: "")
            }
        }
    }

    /// What runs where a type of task has no pick, and how hard it thinks.
    @ViewBuilder
    private func defaultModel(_ model: ModelSettingsScreen.Default) -> some View {
        KitRow(
            title: sidecarText("models_default"),
            supporting: ModelSettingsWords.defaultModel(model),
            end: .go(),
            isEnabled: screen.canChange,
            pill: ModelTierWords.pill(model.tierId)
        ) { isChoosingDefault = true }
        if model.usesId == SdkSidecarModelUsesDefault, !model.efforts.isEmpty {
            KitRow(
                title: sidecarText("models_effort"),
                supporting: model.effort.isEmpty ? nil : model.effort,
                end: .menu(
                    model.efforts.map { effort in
                        KitAction(label: effort, isOn: effort == model.effort) {
                            controller?.setDefault(model.key, effort: effort)
                        }
                    },
                    label: sidecarText("models_effort")
                ),
                isEnabled: screen.canChange
            )
        }
    }

    /// What the person lets their models do: who may read the work, which run,
    /// where, and how their calls leave.
    @ViewBuilder
    private var rules: some View {
        KitRow(
            title: sidecarText("model_tiers_page"),
            supporting: ModelTierWords.offCount(screen.tiersOffCount),
            end: .go(),
            action: links.tiers
        )
        if let every = screen.exits.first {
            let ownCount = screen.exits.dropFirst().filter(\.isOwn).count
            KitRow(
                title: sidecarText("models_exits_row"),
                supporting: KitRules.facts([
                    ModelSettingsWords.way(every.kindId, target: every.target),
                    ownCount == 0 ? nil : "+" + ownCount.formatted(),
                ]),
                end: .go(),
                isSelected: besideId == "exits"
            ) { controller?.openExits(provider: "") }
        }
        if let saved = screen.savedResidency {
            KitRow(
                title: sidecarText("models_residency"),
                supporting: ModelSettingsWords.residency(saved),
                end: .go(),
                isSelected: besideId == "places",
                action: openPlaces
            )
        }
        KitRow(
            title: sidecarText("models_allow"),
            supporting: ModelSettingsWords.allowed(screen),
            end: .go(),
            isSelected: besideId == "allowed",
            isEnabled: screen.canChange
        ) { controller?.editAllowed() }
        KitRow(
            title: sidecarText("delivery_review_title"),
            supporting: sidecarText("delivery_review_scope"),
            end: .go(),
            action: links.reviewer
        )
    }
}

/// The longer cache, and how much of each model's input came from one.
private struct ModelCacheSection: View {
    let cache: ModelSettingsScreen.Cache
    let canChange: Bool
    let controller: ModelSettingsController?

    var body: some View {
        KitSection(
            title: sidecarText("models_cache_longer"),
            note: cache.line.isEmpty ? nil : cache.line
        ) {
            KitChoice(
                label: sidecarText("models_cache_longer"),
                options: [
                    KitOption(id: SdkSidecarModelCacheAuto, label: sidecarText("auto"), isEnabled: canChange),
                    KitOption(id: SdkSidecarModelCacheOff, label: String(localized: "Off"), isEnabled: canChange),
                ],
                selected: cache.modeId,
                onSelect: { controller?.setCacheLonger($0) }
            )
        }
        if !cache.shares.isEmpty {
            KitSection {
                KitRows(rows: cache.shares) { share in
                    KitRow(
                        title: share.name,
                        supporting: ModelWords.lines(share.fullNames, sidecarText("models_cache_share")),
                        end: .value(share.share.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down)))
                    )
                }
            }
        }
    }
}

/// Who a web search goes to, and who else may read it.
enum ModelSearchEngineWords {
    /// One that can't be chosen is shown all the same, and so is the one that is
    /// chosen and that this list doesn't have.
    static func options(_ screen: ModelSettingsScreen) -> [KitOption<String>] {
        var engines = screen.searchEngines
        if !screen.searchEngineId.isEmpty, !engines.contains(where: { $0.id == screen.searchEngineId }) {
            engines.append(.init(id: screen.searchEngineId))
        }
        return engines.map { engine in
            KitOption(
                id: engine.id,
                label: label(engine),
                // of one that isn't in the list nothing is known
                detail: screen.searchEngines.contains(engine) ? detail(engine, among: screen.searchEngines) : nil,
                isEnabled: screen.canChange && engine.stateId.isEmpty
            )
        }
    }

    static func label(_ engine: ModelSettingsScreen.SearchEngine) -> String {
        guard engine.id != SdkSidecarModelSearchEngineAuto else { return sidecarText("models_search_engine_auto") }
        let price = ModelWords.searchPrice(usd: engine.usdPerSearch)
            .map { sidecarText("models_search_engine_price", $0) }
        return KitRules.facts([name(engine), ModelTierWords.pill(engine.tierId)?.words, price]) ?? name(engine)
    }

    private static func name(_ engine: ModelSettingsScreen.SearchEngine) -> String {
        sidecarName(engine.name.isEmpty ? engine.id : engine.name)
    }

    static func detail(
        _ engine: ModelSettingsScreen.SearchEngine, among engines: [ModelSettingsScreen.SearchEngine]
    ) -> String? {
        switch engine.stateId {
        case "": break
        case SdkSidecarModelSearchEngineTeamOff: return sidecarText("models_search_engine_team_off", name(engine))
        case SdkSidecarModelSearchEngineTierOff:
            // it names the switch that the person or their Team turned off, by its tier
            if let tier = ModelTierWords.pill(engine.tierId)?.words {
                return sidecarText("models_search_engine_tier_off", tier)
            }
            return sidecarText("models_search_engine_not_offered", name(engine))
        // whatever the reason, it can't be chosen
        default: return sidecarText("models_search_engine_not_offered", name(engine))
        }
        guard engine.id == SdkSidecarModelSearchEngineAuto else {
            return sidecarText("models_search_engine_one_note", name(engine))
        }
        let takers = engines.filter { $0.id != engine.id && $0.stateId.isEmpty }.map(name)
        switch takers.count {
        case 0: return nil
        case 1: return sidecarText("models_search_engine_one_note", takers[0])
        default: return sidecarText("models_search_engine_auto_note", takers[0], takers[1])
        }
    }
}

/// Why nothing can run, and why the last act wasn't done until the person has
/// read it.
struct ModelSettingsErrors: View {
    let screen: ModelSettingsScreen
    let controller: ModelSettingsController?

    var body: some View {
        if screen.isUnreadable {
            KitSection {
                KitMessage(
                    text: KitRules.facts([sidecarText("models_unreadable"), screen.unreadableReason]) ?? "",
                    isInCard: true
                )
            }
        }
        if !screen.errorId.isEmpty {
            ModelFailure(actId: screen.errorActId, errorId: screen.errorId) { controller?.clearError() }
        }
    }
}

/// What Reset picks for each type of task, read before the one press that does
/// it.
struct ModelResetSheet: View {
    let reset: ModelSettingsScreen.Reset
    /// why the last press changed nothing, as the page's own line is under
    /// the sheet
    var failure: String?
    let controller: ModelSettingsController?

    static func failure(in screen: ModelSettingsScreen) -> String? {
        guard screen.errorActId == SdkSidecarModelActReset, !screen.errorId.isEmpty else { return nil }
        return ModelWords.error(actId: screen.errorActId, errorId: screen.errorId)
    }

    var body: some View {
        KitSheet(heading: sidecarText("picker_reset"), request: reset.asked) {
            KitSection {
                KitRead(
                    shown: reset.shown,
                    words: .page(
                        empty: sidecarText("bot_run_models_empty"),
                        failed: sidecarText("models_unread")
                    ),
                    isInCard: true,
                    onRetry: { controller?.refresh() }
                ) {
                    KitRows(rows: reset.rows) { row in
                        KitRow(
                            title: ModelWords.task(row.taskId),
                            supporting: ModelSettingsWords.resetRow(row),
                            isWhole: true,
                            pill: ModelTierWords.pill(row.tierId)
                        )
                    }
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if reset.isChanged {
                    KitOutcome(sidecarText("models_changed"))
                }
                KitOutcome(failure)
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.cancelReset() },
                    primary: agree,
                    isBusy: reset.isSaving
                )
            }
        }
    }

    /// Waits until each model, its price and who would see the work were on the
    /// screen (decision 1156).
    var agree: KitAction {
        KitAction(
            label: sidecarText("picker_reset"), isEnabled: reset.asked != nil, needsAll: true
        ) { controller?.confirmReset(reset) }
    }
}
