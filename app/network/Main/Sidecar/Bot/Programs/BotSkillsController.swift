//
//  BotSkillsController.swift
//  URnetwork
//
//  The skills of this release by category, the ones the person imported, and
//  what a search finds in SkillHub's library on this device (DESIGN-UI T54), as
//  the sdk's controller has them.
//

import Foundation
import URnetworkSdk

struct BotSkillsScreen: SidecarScreenValue {
    struct Category: Identifiable {
        /// the release's word for it
        let id: String
        let skills: [BotSkill]
    }

    /// One of SkillHub's, which nobody at URnetwork read. Its words are its
    /// author's.
    struct LibrarySkill: Identifiable, Equatable {
        /// names it in what the person does
        let id: String
        let name: String
        let about: String
        /// where its author publishes it: text, and no link
        let repository: String
        let licence: String
        /// the person has one of this name
        var isOwned = false
        var isGetting = false
        /// why the last try to get it copied nothing, "" for none, with the
        /// core's words
        var errorId = ""
        var errorText = ""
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
    /// of what the search finds in the library, nil for no search
    var librarySearch: KitShown?
    /// the best first
    var library: [LibrarySkill] = []

    /// Nil where there is nothing to say of the library: no search, or it isn't
    /// on this device.
    var libraryShown: KitShown? { librarySearch.flatMap { $0.body == .unavailable ? nil : $0 } }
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
            imports: sidecarValues(snapshot.imports?.len(), { snapshot.imports?.get($0) }) { BotSkillImport($0) },
            librarySearch: snapshot.libraryRead.map { KitShown($0) },
            library: sidecarValues(
                snapshot.librarySkills?.len(), { snapshot.librarySkills?.get($0) }, BotSkillsScreen.LibrarySkill.init
            )
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { skills.refresh() }
    func search(_ text: String) { skills.setSearch(text) }
    /// Copies it into the person's own, for all their devices.
    func get(_ skill: BotSkillsScreen.LibrarySkill) { skills.copyLibrarySkill(skill.id) }
}

extension BotSkillsScreen.LibrarySkill {
    init(_ skill: SdkSidecarLibrarySkill) {
        self.init(
            id: skill.key, name: skill.name, about: skill.description, repository: skill.repository,
            licence: skill.license, isOwned: skill.isOwned, isGetting: skill.getting, errorId: skill.errorId,
            errorText: skill.errorText
        )
    }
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
