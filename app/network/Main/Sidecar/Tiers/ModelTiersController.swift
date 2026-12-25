//
//  ModelTiersController.swift
//  URnetwork
//
//  "Who can read your work" (DESIGN-UI T86) over the sdk's
//  SidecarModelTiersViewController. The three tiers, who is in each and what
//  the page says of them are the core's and the signed policy's; so is
//  whether the page was accepted.
//

import Foundation
import URnetworkSdk

struct ModelTiersScreen: SidecarScreenValue {
    struct Tier: Identifiable {
        let id: String
        /// an SdkSidecarModelTier*
        let tierId: String
        /// signed, in the app's language, and shown as it is
        let text: String
        let isOn: Bool
        let canChange: Bool
        let isChanging: Bool
        /// an SdkSidecarModelTierLock* and who set it, "" for neither
        let lockId: String
        let lockedBy: String
        let companies: [Company]
    }

    struct Company: Identifiable {
        let id: String
        let name: String
        /// an SdkSidecarModelTierCompany*, for the words round the name
        let kindId: String
        let isNew: Bool
        /// an SdkSidecarModelTierCompanyOff*, "" for one that may be used
        let offId: String
        let canOpen: Bool
    }

    /// A company's whole disclosure.
    struct CompanyPage {
        let id: String
        let name: String
        let kindId: String
        let tierId: String
        let shown: KitShown
        let text: DisclosureText?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// signed, "" until it is read
    var title = ""
    var tiers: [Tier] = []
    /// the signed sentence on mail, calendar and files
    var note = ""
    /// what Continue names
    var textVersion: Int64 = 0
    /// here or on another device
    var isAccepted = false
    var canAccept = false
    var isAccepting = false
    /// since the person accepted it, or while they read
    var isChanged = false
    var company: CompanyPage?
    var errorId = ""

    /// What Continue agrees to, all of it.
    var asked: AnyHashable {
        AnyHashable([textVersion.description, title, note] + tiers.map(\.text))
    }
}

final class ModelTiersController: SidecarScreenController {
    private let tiers: SdkSidecarModelTiersViewController

    init?(_ source: SidecarSource) {
        guard let tiers = source.sidecar.openModelTiersViewController(source.api, locale: SidecarHost.languageTag) else {
            return nil
        }
        self.tiers = tiers
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = tiers.add(ModelTiersChanges(changed))
        return { sub?.close() }
    }

    func start() { tiers.start() }
    func stop() { tiers.stop() }
    func close() { tiers.close() }

    func read(after held: ModelTiersScreen?) -> ModelTiersScreen? {
        guard let snapshot = tiers.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = ModelTiersScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.title = snapshot.title
        next.tiers = sidecarValues(snapshot.tiers?.len(), { snapshot.tiers?.get($0) }, ModelTiersScreen.Tier.init)
        next.note = snapshot.note
        next.textVersion = snapshot.textVersion
        next.isAccepted = snapshot.accepted
        next.canAccept = snapshot.canAccept
        next.isAccepting = snapshot.accepting
        next.isChanged = snapshot.changed
        next.company = snapshot.company.map {
            .init(
                id: $0.key, name: $0.name, kindId: $0.kindId, tierId: $0.tierId, shown: KitShown($0.read),
                text: $0.text.map { DisclosureText($0) }
            )
        }
        next.errorId = snapshot.errorId
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { tiers.refresh() }
    func setTier(_ tier: ModelTiersScreen.Tier, isOn: Bool) { tiers.setTier(tier.tierId, on: isOn) }
    /// Continue: the permission, for the text that was shown.
    func accept(textVersion: Int64) { tiers.accept(textVersion) }
    func openCompany(_ company: ModelTiersScreen.Company) { tiers.openCompany(company.id) }
    func closeCompany() { tiers.closeCompany() }
    func clearError() { tiers.clearError() }
}

/// The controller's listener, on an sdk thread.
private final class ModelTiersChanges: NSObject, SdkSidecarModelTiersViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func modelTiersViewChanged() {
        changed()
    }
}

private extension ModelTiersScreen.Tier {
    init(_ row: SdkSidecarModelTierRow) {
        id = row.key
        tierId = row.tierId
        text = row.text
        isOn = row.on
        canChange = row.canChange
        isChanging = row.changing
        lockId = row.lockId
        lockedBy = row.lockByName
        companies = sidecarValues(row.companies?.len(), { row.companies?.get($0) }) {
            .init(
                id: $0.key, name: $0.name, kindId: $0.kindId, isNew: $0.isNew, offId: $0.offId, canOpen: $0.canOpen
            )
        }
    }
}
