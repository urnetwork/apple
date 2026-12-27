//
//  ModelSettingsController.swift
//  URnetwork
//
//  Settings > Models over the sdk's SidecarModelSettingsViewController: what
//  each type of task runs on (DESIGN-UI T49), which models are allowed, where
//  they may run (T62), and how their calls leave (T24).
//

import Foundation
import URnetworkSdk

struct ModelSettingsScreen: SidecarScreenValue {
    /// What a type of task runs on.
    struct Pick: Identifiable {
        let taskId: String
        /// an SdkSidecarModelUses*
        let usesId: String
        let worker: String
        let mentor: String
        let isLocal: Bool
        let isUnavailable: Bool
        /// an SdkSidecarModelTier*, the lower one of a pair
        let tierId: String

        var id: String { taskId }
    }

    /// What runs where a type of task has no pick.
    struct Default {
        /// an SdkSidecarModelUses* other than a pick
        let usesId: String
        let key: String
        let name: String
        let isLocal: Bool
        let effort: String
        let efforts: [String]
        let isUnavailable: Bool
        let tierId: String
    }

    struct Cache {
        /// an SdkSidecarModelCache*
        let modeId: String
        /// what it does, in the core's words
        let line: String
        let shares: [CacheShare]
    }

    /// Who web searches may go to.
    struct SearchEngine: Identifiable, Equatable {
        /// an SdkSidecarModelSearchEngine*, or a company that a newer app chose
        let id: String
        /// the company's own, "" for the automatic choice
        var name = ""
        /// the least a search costs, an exact decimal number of dollars, "" for not
        /// known
        var usdPerSearch = ""
        /// its privacy tier, an SdkSidecarModelTier*, "" where nothing says one
        var tierId = ""
        /// why it can't be chosen, an SdkSidecarModelSearchEngine*, "" where it can
        var stateId = ""
    }

    /// How much of a model's input came from a cache.
    struct CacheShare: Identifiable {
        let name: String
        let fullNames: [String]
        /// 0 to 1, rounded down
        let share: Double

        var id: String { ([name] + fullNames).joined(separator: "\n") }
    }

    /// A rule of where models may run.
    struct Residency: Equatable {
        /// an SdkSidecarModelResidency*
        let ruleId: String
        /// the codes of places, only for the rules that have some
        let places: [String]

        var hasPlaces: Bool {
            ruleId == SdkSidecarModelResidencyAllow || ruleId == SdkSidecarModelResidencyDeny
        }
    }

    /// How one provider's calls leave now.
    struct Exit: Identifiable {
        /// "" for every provider together
        let provider: String
        let providerName: String
        /// every model of it runs in a TEE and never sees the address
        let isTee: Bool
        /// an SdkSidecarModelExit*, with the country or the name after it
        let kindId: String
        let target: String
        /// the person chose it for this provider alone
        let isOwn: Bool

        var id: String { provider }
    }

    /// A way there is.
    struct Way: Identifiable {
        let id: String
        /// an SdkSidecarModelExit*, with the country or the name after it
        let kindId: String
        let target: String
        let isChosen: Bool
        /// a run just found it away
        let isAway: Bool
        let canChoose: Bool
        let refusedId: String
        /// the core's words for another reason
        let refusal: String
    }

    /// T24, while it is open.
    struct Exits {
        let shown: KitShown
        let now: Exit?
        let ways: [Way]
    }

    struct Allowed: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let fullNames: [String]
        let providerName: String
        let label: String
        let isLocal: Bool
        let isAllowed: Bool
        let tierId: String
    }

    /// The page of the allowed models, while it is open.
    struct Allowing {
        var rows = SidecarRows<Allowed>()
        var query = ""
        /// the names they take, of the most there may be
        var nameCount = 0
        var mostNameCount = 0
        var canSave = false
        var isSaving = false
    }

    struct ResetRow: Identifiable {
        let taskId: String
        let name: String
        let price: String
        let privacy: String
        let isLocal: Bool
        let isFree: Bool
        let disclosures: [String]
        let tierId: String

        var id: String { taskId }
    }

    /// The question of Reset.
    struct Reset {
        let shown: KitShown
        let rows: [ResetRow]
        /// what the answer names, "" while there is nothing to confirm
        let revision: String
        /// the recommendations changed while they were shown
        let isChanged: Bool
        let isSaving: Bool

        /// What Reset agrees to, nil while none of it shows. Other
        /// recommendations are another question.
        var asked: AnyHashable? {
            shown.body == .content && !revision.isEmpty ? AnyHashable(revision) : nil
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var canChange = false
    /// they don't read, so no model may run, and why in the core's words
    var isUnreadable = false
    var unreadableReason = ""
    var picks: [Pick] = []
    var defaultModel: Default?
    var tiersOffCount = 0
    /// nil where the longer cache can't be chosen
    var cache: Cache?
    /// the one that is chosen, and the choices, none of which show where there is
    /// nothing to choose
    var searchEngineId = ""
    var searchEngines: [SearchEngine] = []
    var allowsEvery = true
    var allowedCount = 0
    var allowing: Allowing?
    /// as it is chosen on the page and as it is saved, nil where this device
    /// can't change it
    var residency: Residency?
    var savedResidency: Residency?
    var canSaveResidency = false
    /// the codes of every place that a rule can name
    var places: [String] = []
    var teamResidency: Residency?
    /// what any rule but anywhere turns off
    var unnamedHolders: [String] = []
    var noTeeProviders: [String] = []
    /// for every provider first, then for each one
    var exits: [Exit] = []
    var exitsPage: Exits?
    var reset: Reset?
    /// the last act that was not done
    var errorActId = ""
    var errorId = ""
}

/// Where Settings > Models opens at T24: for a provider, "" for every one.
/// `away` is the way that a run just found it could not take: it is marked,
/// and nothing is chosen for the person.
struct ModelExitsAt: Hashable {
    var provider = ""
    var away = ""
}

final class ModelSettingsController: SidecarScreenController {
    private let settings: SdkSidecarModelSettingsViewController
    private var exits: ModelExitsAt?

    init?(_ source: SidecarSource, exits: ModelExitsAt? = nil) {
        guard let settings = source.sidecar.openModelSettingsViewController(source.api) else { return nil }
        self.settings = settings
        self.exits = exits
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = settings.add(ModelSettingsChanges(changed))
        return { sub?.close() }
    }

    func start() {
        settings.start()
        if let exits {
            // once: the person can go back from it
            self.exits = nil
            settings.openExits(exits.provider, away: exits.away)
        }
    }

    func stop() { settings.stop() }
    func close() { settings.close() }

    func read(after held: ModelSettingsScreen?) -> ModelSettingsScreen? {
        sidecarRead(after: held, from: ModelSettingsScreen(), since: settings.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.canChange = snapshot.canChange
            next.isUnreadable = snapshot.unreadable
            next.unreadableReason = snapshot.unreadableReason
            next.picks = sidecarValues(snapshot.picks?.len(), { snapshot.picks?.get($0) }) {
                .init(
                    taskId: $0.task, usesId: $0.uses, worker: $0.worker, mentor: $0.mentor, isLocal: $0.local,
                    isUnavailable: $0.unavailable, tierId: $0.tierId
                )
            }
            next.defaultModel = snapshot.defaultModel.map {
                .init(
                    usesId: $0.uses, key: $0.key, name: $0.name, isLocal: $0.local, effort: $0.effort,
                    efforts: $0.efforts.map(sidecarStrings) ?? [], isUnavailable: $0.unavailable, tierId: $0.tierId
                )
            }
            next.tiersOffCount = Int(snapshot.tiersOffCount)
            next.cache = !snapshot.canSetCache ? nil : .init(
                modeId: snapshot.cacheLonger,
                line: snapshot.cacheLine,
                shares: sidecarValues(snapshot.cacheRows?.len(), { snapshot.cacheRows?.get($0) }) {
                    .init(
                        name: $0.name, fullNames: $0.fullNames.map(sidecarStrings) ?? [],
                        share: Double($0.cachedBasisPoints) / 10_000
                    )
                }
            )
            next.searchEngineId = snapshot.searchEngine
            next.searchEngines = sidecarValues(snapshot.searchEngines?.len(), { snapshot.searchEngines?.get($0) }) {
                .init(id: $0.id_, name: $0.name, usdPerSearch: $0.usdPerSearch, tierId: $0.tierId, stateId: $0.stateId)
            }
            next.allowsEvery = snapshot.allowsEvery
            next.allowedCount = snapshot.allowedCount
            next.residency = snapshot.residency.map(ModelSettingsScreen.Residency.init)
            next.savedResidency = snapshot.residencySaved.map(ModelSettingsScreen.Residency.init)
            next.canSaveResidency = snapshot.canSaveResidency
            // the longest list here, which never changes
            if next.places.count != (snapshot.places?.len() ?? 0) {
                next.places = snapshot.places.map(sidecarStrings) ?? []
            }
            next.teamResidency = snapshot.teamResidency.map(ModelSettingsScreen.Residency.init)
            next.unnamedHolders = snapshot.unnamedHolders.map(sidecarStrings) ?? []
            next.noTeeProviders = snapshot.noTeeProviders.map(sidecarStrings) ?? []
            next.exits = sidecarValues(
                snapshot.exits?.len(), { snapshot.exits?.get($0) }, ModelSettingsScreen.Exit.init
            )
            next.exitsPage = snapshot.exitsPage.map(ModelSettingsScreen.Exits.init)
            next.reset = snapshot.reset.map(ModelSettingsScreen.Reset.init)
            next.errorActId = snapshot.errorAct
            next.errorId = snapshot.errorId
            return Self.readAllowed(snapshot.allow, into: &next)
        }
    }

    private static func readAllowed(_ page: SdkSidecarModelAllowPage?, into screen: inout ModelSettingsScreen) -> Bool {
        guard let page else {
            screen.allowing = nil
            return true
        }
        var next = screen.allowing ?? .init()
        next.query = page.query
        next.nameCount = page.nameCount
        next.mostNameCount = page.nameMaxCount
        next.canSave = page.canSave
        next.isSaving = page.saving
        let applied = next.rows.apply(page.list) { index in
            page.rows?.get(index).map {
                .init(
                    id: $0.key, version: $0.version, name: $0.name, fullNames: $0.fullNames.map(sidecarStrings) ?? [],
                    providerName: $0.providerName, label: $0.label, isLocal: $0.local, isAllowed: $0.allowed,
                    tierId: $0.tierId
                )
            }
        }
        screen.allowing = next
        return applied
    }

    // MARK: what the person does. Each returns at once

    func refresh() { settings.refresh() }
    func clearError() { settings.clearError() }
    /// The model that runs where a type has no pick, at an effort, "" for its
    /// own.
    func setDefault(_ model: String, effort: String) { settings.setDefault(model, effort: effort) }
    func setCacheLonger(_ modeId: String) { settings.setCacheLonger(modeId) }
    func setSearchEngine(_ engineId: String) { settings.setSearchEngine(engineId) }

    func setResidencyRule(_ ruleId: String) { settings.setResidencyRule(ruleId) }
    func setResidencyPlace(_ place: String, isOn: Bool) { settings.setResidencyPlace(place, on: isOn) }
    func saveResidency() { settings.saveResidency() }

    func editAllowed() { settings.editAllowed() }
    func setAllowed(_ row: ModelSettingsScreen.Allowed, isAllowed: Bool) { settings.setAllowed(row.id, allowed: isAllowed) }
    func setAllowedQuery(_ query: String) { settings.setAllowedQuery(query) }
    func loadMoreAllowed() { settings.loadMoreAllowed() }
    func saveAllowed() { settings.saveAllowed() }
    func allowEvery() { settings.allowEvery() }

    func openReset() { settings.openReset() }
    func cancelReset() { settings.cancelReset() }
    func confirmReset(_ reset: ModelSettingsScreen.Reset) { settings.confirmReset(reset.revision) }

    func openExits(provider: String) { settings.openExits(provider, away: "") }
    func choose(_ way: ModelSettingsScreen.Way) { settings.chooseExit(way.id) }

    /// Leaves whichever page is open. What was chosen there and not saved goes
    /// with it.
    func closeDetail() {
        settings.closeExits()
        settings.cancelAllowed()
        settings.cancelResidency()
    }
}

/// The controller's listener, on an sdk thread.
private final class ModelSettingsChanges: NSObject, SdkSidecarModelSettingsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelSettingsViewChanged() {
        changed()
    }
}

private extension ModelSettingsScreen.Residency {
    init(_ residency: SdkSidecarModelResidency) {
        self.init(ruleId: residency.rule, places: residency.places.map(sidecarStrings) ?? [])
    }
}

private extension ModelSettingsScreen.Exit {
    init(_ exit: SdkSidecarModelExit) {
        self.init(
            provider: exit.provider, providerName: exit.providerName, isTee: exit.tee, kindId: exit.kind,
            target: exit.target, isOwn: exit.own
        )
    }
}

private extension ModelSettingsScreen.Exits {
    init(_ page: SdkSidecarModelExitsPage) {
        self.init(
            shown: KitShown(page.read),
            now: page.now.map(ModelSettingsScreen.Exit.init),
            ways: sidecarValues(page.rows?.len(), { page.rows?.get($0) }) {
                .init(
                    id: $0.key, kindId: $0.kind, target: $0.target, isChosen: $0.chosen, isAway: $0.away,
                    canChoose: $0.canChoose, refusedId: $0.refusedBy, refusal: $0.refusal
                )
            }
        )
    }
}

private extension ModelSettingsScreen.Reset {
    init(_ review: SdkSidecarModelResetReview) {
        self.init(
            shown: KitShown(review.read),
            rows: sidecarValues(review.rows?.len(), { review.rows?.get($0) }) {
                .init(
                    taskId: $0.task, name: $0.name, price: $0.price, privacy: $0.privacy, isLocal: $0.local,
                    isFree: $0.free, disclosures: $0.disclosures.map(sidecarStrings) ?? [], tierId: $0.tierId
                )
            },
            revision: review.revision,
            isChanged: review.changed,
            isSaving: review.saving
        )
    }
}
