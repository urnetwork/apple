//
//  BotSkillsController.swift
//  URnetwork
//
//  The skills of this release by category, and the ones the person imported
//  (DESIGN-UI T54), as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

struct BotSkillsScreen: SidecarScreenValue {
    struct Category: Identifiable {
        /// the release's word for it
        let id: String
        let skills: [BotSkill]
    }

    var version: Int64 = 0
    /// of the release
    var shown = KitShown.loading
    var search = ""
    var categories: [Category] = []
    var matchCount = 0
    /// nobody can get or import one yet, and none has a price
    var isNotYet = false
    var importsShown = KitShown.loading
    /// those with a warning first
    var imports: [BotSkillImport] = []
}

final class BotSkillsController: SidecarScreenController {
    private let skills: SdkSidecarSkillsViewController

    init?(_ source: SidecarSource) {
        guard let skills = source.sidecar.openSkillsViewController(source.api) else { return nil }
        self.skills = skills
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = skills.add(BotSkillsChanges(changed))
        return { sub?.close() }
    }

    func start() { skills.start() }
    func stop() { skills.stop() }
    func close() { skills.close() }

    func read(after held: BotSkillsScreen?) -> BotSkillsScreen? {
        guard let snapshot = skills.getSnapshot() else { return nil }
        return BotSkillsScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            search: snapshot.search,
            categories: sidecarValues(snapshot.categories?.len(), { snapshot.categories?.get($0) }) { category in
                .init(
                    id: category.name,
                    skills: sidecarValues(category.skills?.len(), { category.skills?.get($0) }) { BotSkill($0) }
                )
            },
            matchCount: snapshot.matchCount,
            isNotYet: snapshot.installState == SdkSidecarInstallNotYet,
            importsShown: KitShown(snapshot.importsRead),
            imports: sidecarValues(snapshot.imports?.len(), { snapshot.imports?.get($0) }) { BotSkillImport($0) }
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { skills.refresh() }
    func search(_ text: String) { skills.setSearch(text) }
}

private final class BotSkillsChanges: NSObject, SdkSidecarSkillsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func skillsChanged() {
        changed()
    }
}
