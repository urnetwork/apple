//
//  ModelSettingsPages.swift
//  URnetwork
//
//  The pages of Settings > Models: how calls leave (DESIGN-UI T24), where
//  models may run (T62), and which are allowed.
//

import SwiftUI
import URnetworkSdk

/// T24: for every provider or one of them, how its calls leave now and the
/// ways there are, under what each lets the company see. One that can't be
/// chosen stays, with why.
struct ModelExitsPage: View {
    let screen: ModelSettingsScreen
    let page: ModelSettingsScreen.Exits
    let controller: ModelSettingsController?

    var body: some View {
        KitScreen(title: sidecarText("models_exits_title")) {
            ModelSettingsErrors(screen: screen, controller: controller)
            if 1 < screen.exits.count {
                KitSection {
                    KitFilters(
                        options: screen.exits.map {
                            KitOption(
                                id: $0.provider,
                                label: $0.providerName.isEmpty ? sidecarText("models_exits_all") : $0.providerName
                            )
                        },
                        selected: [page.now?.provider ?? ""],
                        onToggle: { controller?.openExits(provider: $0) }
                    )
                }
            }
            if page.now?.isTee == true {
                KitPageNote(sidecarText("models_exits_tee"))
            }
            KitRead(
                shown: page.shown,
                words: .page(
                    empty: sidecarText("models_exits_refused_policy"),
                    failed: sidecarText("models_unread"),
                    notAllowed: sidecarText("sidecar_state_unavailable")
                ),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if page.shown.body == .content {
                // what the company sees is said once over the ways it is true
                // of, and is read before they are chosen from
                ForEach(Self.groups(page.ways)) { group in
                    KitSection(title: group.title.isEmpty ? nil : group.title) {
                        KitRows(rows: group.rows) { way in
                            ModelExitsWayRow(way: way, isOwn: page.now?.isOwn != false) { controller?.choose(way) }
                        }
                    }
                }
            }
        }
    }

    /// The ways under what each lets the company see, in the order they come.
    static func groups(_ ways: [ModelSettingsScreen.Way]) -> [KitFoldGroup<ModelSettingsScreen.Way>] {
        var titles: [String] = []
        var rows: [String: [ModelSettingsScreen.Way]] = [:]
        for way in ways {
            let title = ModelSettingsWords.sees(way.kindId) ?? ""
            if rows[title] == nil {
                titles.append(title)
            }
            rows[title, default: []].append(way)
        }
        return titles.map { KitFoldGroup(id: $0, title: $0, rows: rows[$0] ?? []) }
    }
}

/// A way that calls can leave. What a person chooses by is never cut.
struct ModelExitsWayRow: View {
    let way: ModelSettingsScreen.Way
    /// the person chose it for this provider alone
    let isOwn: Bool
    /// nil where there is nothing to choose with yet
    let onChoose: (() -> Void)?

    var body: some View {
        KitRow(
            title: ModelSettingsWords.way(way.kindId, target: way.target),
            supporting: KitRules.facts([
                way.isChosen && !isOwn ? sidecarText("models_exits_not_chosen") : nil,
                ModelSettingsWords.refusal(way),
            ]),
            end: .choice(isChosen: way.isChosen),
            isEnabled: way.canChoose || way.isChosen,
            isWhole: true,
            action: way.canChoose ? onChoose : nil
        )
    }
}

/// T62: a rule chosen here is a draft until Save. The team's own rule holds
/// beside it and is only shown.
struct ModelPlacesPage: View {
    let screen: ModelSettingsScreen
    let residency: ModelSettingsScreen.Residency
    let controller: ModelSettingsController?

    @State private var query = ""
    @State private var places: [ModelPlace] = []

    private static let rules = [
        SdkSidecarModelResidencyAnywhere, SdkSidecarModelResidencyCustodian, SdkSidecarModelResidencyAllow,
        SdkSidecarModelResidencyDeny,
    ]

    var body: some View {
        KitScreen(
            title: sidecarText("models_residency"),
            primary: KitAction(label: String(localized: "Save"), isEnabled: screen.canSaveResidency) {
                controller?.saveResidency()
            }
        ) {
            ModelSettingsErrors(screen: screen, controller: controller)
            if let team = screen.teamResidency {
                KitSection(title: sidecarText("models_team_rule")) {
                    KitGroup {
                        KitRow(title: ModelSettingsWords.residency(team), isWhole: true)
                    }
                }
            }
            KitSection(note: sidecarText("models_residency_line")) {
                KitGroup {
                    ForEach(Self.rules, id: \.self) { ruleId in
                        KitRow(
                            title: ModelSettingsWords.rule(ruleId),
                            end: .choice(isChosen: ruleId == residency.ruleId),
                            isEnabled: screen.canChange,
                            isWhole: true
                        ) { controller?.setResidencyRule(ruleId) }
                    }
                }
            }
            if residency.ruleId != SdkSidecarModelResidencyAnywhere {
                KitPageNote(
                    ModelSettingsWords.names(screen.unnamedHolders).map { sidecarText("models_residency_off_holder", $0) }
                )
                KitPageNote(
                    ModelSettingsWords.names(screen.noTeeProviders).map { sidecarText("models_residency_off_tee", $0) }
                )
            }
            if residency.hasPlaces {
                choice
            }
        }
        .task(id: screen.places) {
            places = ModelPlace.list(screen.places)
        }
    }

    @ViewBuilder
    private var choice: some View {
        let near = near
        if !near.isEmpty, query.isEmpty {
            KitSection {
                KitFilters(
                    options: near.map { KitOption(id: $0.id, label: $0.name, isEnabled: screen.canChange) },
                    selected: Set(residency.places),
                    onToggle: toggle
                )
            }
        }
        KitSection {
            KitSearch(text: $query, label: String(localized: "Country"))
        }
        KitSection {
            KitRows(rows: query.isEmpty ? places : places.filter { $0.matches(query) }) { place in
                KitRow(
                    title: place.name,
                    end: .choice(isChosen: residency.places.contains(place.id)),
                    isEnabled: screen.canChange,
                    isWhole: true
                ) { toggle(place.id) }
            }
        }
    }

    /// The likely ones first, over every place.
    private var near: [ModelPlace] {
        var ids = [SdkSidecarModelPlaceEurope, "US"]
        if let own = Locale.current.region?.identifier, !ids.contains(own) {
            ids.append(own)
        }
        return ids.compactMap { id in places.first { $0.id == id } }
    }

    private func toggle(_ id: String) {
        controller?.setResidencyPlace(id, isOn: !residency.places.contains(id))
    }
}

/// The models that may run, all or those checked.
struct ModelAllowedPage: View {
    let screen: ModelSettingsScreen
    let page: ModelSettingsScreen.Allowing
    let controller: ModelSettingsController?

    @State private var query = ""

    var body: some View {
        KitScreen(title: sidecarText("models_allow")) {
            // a save that was refused leaves the page open
            ModelSettingsErrors(screen: screen, controller: controller)
            KitPageNote(sidecarText("models_allow_line"))
            if 12 < (page.rows.edges.totalCount ?? 0) || !query.isEmpty {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("burner_search_title"))
                }
            }
            KitSection {
                if page.rows.rows.isEmpty {
                    KitMessage(text: sidecarText("picker_none"), isInCard: true)
                } else {
                    KitRows(rows: page.rows.rows) { row in
                        KitRow(
                            title: row.name,
                            supporting: ModelWords.lines(
                                row.fullNames,
                                KitRules.facts([
                                    row.providerName,
                                    row.isLocal ? sidecarText("picker_free") : row.tierId.isEmpty ? row.label : nil,
                                ])
                            ),
                            end: .choice(isChosen: row.isAllowed),
                            isEnabled: !page.isSaving,
                            isWhole: true
                        ) { controller?.setAllowed(row, isAllowed: !row.isAllowed) }
                    }
                }
            }
            BurnerMore(edges: page.rows.edges, count: page.rows.rows.count, failed: sidecarText("models_unread")) {
                controller?.loadMoreAllowed()
            }
        }
        .kitFoot {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                if page.mostNameCount < page.nameCount {
                    KitOutcome(sidecarText("models_allow_too_many", page.nameCount, page.mostNameCount))
                }
                KitButtonPair(
                    secondary: KitAction(
                        label: sidecarText("models_allow_every_action"), isEnabled: !page.isSaving
                    ) { controller?.allowEvery() },
                    primary: KitAction(label: String(localized: "Save"), isEnabled: page.canSave) {
                        controller?.saveAllowed()
                    },
                    isBusy: page.isSaving
                )
            }
        }
        .onChange(of: query) { controller?.setAllowedQuery($0) }
    }
}
