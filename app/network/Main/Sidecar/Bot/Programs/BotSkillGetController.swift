//
//  BotSkillGetController.swift
//  URnetwork
//
//  One skill until it is imported, and all that importing it means (DESIGN-UI
//  T55 and T56): of the release, behind a link, in a file, or a copy of one
//  there is. As the sdk's controller has it.
//

import Foundation
import URnetworkSdk

/// What is imported.
enum BotSkillGetOf: Hashable {
    /// of the release, by its key
    case featured(String)
    /// "" for one that is typed there
    case link(String)
    /// with other values: of an import, or of a skill of the release
    case copy(name: String, isFeatured: Bool)
    /// a file that T17 opened, by the digest it had then
    case file(path: String, sha256: String)
}

struct BotSkillGetScreen: SidecarScreenValue {
    /// A value as it is typed.
    struct Field: Identifiable {
        /// an SdkSidecarSkillField* value
        let id: String
        let text: String
        let isFit: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil for one that is not of the release
    var skill: BotSkill?
    var link = ""
    var canLink = false
    /// nobody can get or import one yet: a skill of the release can be read
    var isNotYet = false
    /// "" for no copy
    var copyOf = ""
    var preview: BotSkillPreview?
    /// empty where the values are fixed
    var fields: [Field] = []
    var isChanged = false
    var review = BotReview()
    // once it is imported: its name, and an SdkSidecarSkillPhase* value
    var receiptName = ""
    var receiptPhaseId = ""

    var isImported: Bool { !receiptPhaseId.isEmpty }
}

final class BotSkillGetController: SidecarScreenController {
    private let skill: SdkSidecarSkillGetViewController

    init?(_ source: SidecarSource, of: BotSkillGetOf) {
        let sidecar = source.sidecar
        let skill: SdkSidecarSkillGetViewController?
        switch of {
        case .featured(let id): skill = sidecar.openSkillGetViewController(source.api, name: id)
        case .link(let link): skill = sidecar.openSkillLinkViewController(source.api, link: link)
        case .copy(let name, let isFeatured):
            skill = sidecar.openSkillCopyViewController(source.api, name: name, isFeatured: isFeatured)
        case .file(let path, let sha256):
            skill = sidecar.openSkillFileViewController(source.api, path: path, sha256: sha256)
        }
        guard let skill else { return nil }
        self.skill = skill
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = skill.add(BotSkillGetChanges(changed))
        return { sub?.close() }
    }

    func start() { skill.start() }
    func stop() { skill.stop() }
    func close() { skill.close() }

    func read(after held: BotSkillGetScreen?) -> BotSkillGetScreen? {
        guard let snapshot = skill.getSnapshot() else { return nil }
        return BotSkillGetScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            skill: snapshot.skill.map(BotSkill.init),
            link: snapshot.link,
            canLink: snapshot.canLink,
            isNotYet: snapshot.installState == SdkSidecarInstallNotYet,
            copyOf: snapshot.copyOf,
            preview: snapshot.preview.flatMap(BotSkillPreview.init),
            fields: sidecarValues(snapshot.fields?.len(), { snapshot.fields?.get($0) }) {
                .init(id: $0.key, text: $0.text, isFit: $0.fits)
            },
            isChanged: snapshot.changed,
            review: BotReview(snapshot.review),
            receiptName: snapshot.receipt?.name ?? "",
            receiptPhaseId: snapshot.receipt?.phase ?? ""
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { skill.refresh() }
    func setLink(_ text: String) { skill.setLink(text) }
    func setField(_ id: String, _ text: String) { skill.setField(id, text: text) }
    func setItem(_ item: BotSkillItem, _ isOn: Bool) { skill.setItem(item.id, enabled: isOn) }
    func review() { skill.review() }
    /// From the review to the values, which stand.
    func back() { skill.back() }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        skill.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func get(_ reviewVersion: Int64) { skill.get(reviewVersion) }
}

private final class BotSkillGetChanges: NSObject, SdkSidecarSkillGetListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func skillGetChanged() {
        changed()
    }
}
