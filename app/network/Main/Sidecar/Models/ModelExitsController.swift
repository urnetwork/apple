//
//  ModelExitsController.swift
//  URnetwork
//
//  How the calls to a model leave (DESIGN-UI T24), over the part of the sdk's
//  SidecarModelSettingsViewController that has it.
//

import Foundation
import URnetworkSdk

struct ModelExitsScreen: SidecarScreenValue {
    /// How one provider's calls leave now.
    struct Exit: Identifiable {
        /// "" for every provider together
        let provider: String
        let providerName: String
        /// every model of it runs in a TEE and never sees the address
        let isTee: Bool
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

    var version: Int64 = 0
    var exits: [Exit] = []
    var shown = KitShown.loading
    /// the one that is open
    var now: Exit?
    var ways: [Way] = []
    /// the last choice was not saved
    var hasFailed = false
}

final class ModelExitsController: SidecarScreenController {
    private let settings: SdkSidecarModelSettingsViewController
    private let provider: String
    private let away: String
    private var hasOpened = false

    /// `provider` is "" for every one. `away` is the way that a run just found
    /// it could not take: it is marked, and nothing is chosen for the person.
    init?(_ source: SidecarSource, provider: String, away: String) {
        guard let settings = source.sidecar.openModelSettingsViewController(source.api) else { return nil }
        self.settings = settings
        self.provider = provider
        self.away = away
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = settings.add(ModelExitsChanges(changed))
        return { sub?.close() }
    }

    func start() {
        settings.start()
        if !hasOpened {
            hasOpened = true
            settings.openExits(provider, away: away)
        }
    }

    func stop() { settings.stop() }
    func close() { settings.close() }

    func read(after held: ModelExitsScreen?) -> ModelExitsScreen? {
        guard let snapshot = settings.getSnapshotSince(held?.version ?? 0) else { return nil }
        let page = snapshot.exitsPage
        return ModelExitsScreen(
            version: snapshot.version,
            exits: sidecarValues(snapshot.exits?.len(), { snapshot.exits?.get($0) }, ModelExitsScreen.Exit.init),
            shown: page.map { KitShown($0.read) } ?? .loading,
            now: page?.now.map(ModelExitsScreen.Exit.init),
            ways: sidecarValues(page?.rows?.len(), { page?.rows?.get($0) }) {
                .init(
                    id: $0.key, kindId: $0.kind, target: $0.target, isChosen: $0.chosen, isAway: $0.away,
                    canChoose: $0.canChoose, refusedId: $0.refusedBy, refusal: $0.refusal
                )
            },
            hasFailed: !snapshot.errorId.isEmpty
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { settings.refresh() }
    func open(provider: String) { settings.openExits(provider, away: "") }
    func choose(_ way: ModelExitsScreen.Way) { settings.chooseExit(way.id) }
    func clearFailure() { settings.clearError() }
}

/// The controller's listener, on an sdk thread.
private final class ModelExitsChanges: NSObject, SdkSidecarModelSettingsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelSettingsViewChanged() {
        changed()
    }
}

private extension ModelExitsScreen.Exit {
    init(_ exit: SdkSidecarModelExit) {
        provider = exit.provider
        providerName = exit.providerName
        isTee = exit.tee
        isOwn = exit.own
    }
}
