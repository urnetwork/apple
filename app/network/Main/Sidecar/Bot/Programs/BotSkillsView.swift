//
//  BotSkillsView.swift
//  URnetwork
//
//  The skills of this release (DESIGN-UI T54), under the ones the person
//  imported, and one of either beside the list or over it. A search also finds
//  those of SkillHub's library on this device, under them.
//

import SwiftUI
import URnetworkSdk

struct BotSkillsView: View {
    /// What is open from the list.
    private enum Open {
        case skill(String)
        case imported(String)

        // one key names it, for the page that holds it open
        init?(key: String?) {
            guard let key, let mark = key.first else { return nil }
            self = mark == "s" ? .skill(String(key.dropFirst())) : .imported(String(key.dropFirst()))
        }

        var key: String {
            switch self {
            case .skill(let id): return "s" + id
            case .imported(let id): return "i" + id
            }
        }
    }

    let links: BotProgramLinks

    var body: some View {
        SidecarDetailScreen(
            open: BotSkillsController.init,
            detailId: { _, key in key }
        ) { screen, controller, open in
            BotSkillsList(
                screen: screen, controller: controller,
                onSkill: { open(Open.skill($0.id).key) },
                onImport: { open(Open.imported($0.id).key) },
                onLink: { links.open(.programPage(.skillLink(""))) }
            )
        } detail: { _, key, _ in
            switch Open(key: key) {
            case .skill(let id):
                BotSkillGetView(of: .featured(id)) { links.open(.programPage(.skillImport($0))) }
            case .imported(let id):
                BotSkillImportView(id: id, links: links, onDone: {})
            case nil:
                EmptyView()
            }
        }
        .environment(\.sidecarPages, nil)
    }
}

private struct BotSkillsList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @State private var query = ""

    let screen: BotSkillsScreen?
    let controller: BotSkillsController?
    let onSkill: (BotSkill) -> Void
    let onImport: (BotSkillImport) -> Void
    let onLink: () -> Void

    var body: some View {
        KitScreen(
            title: sidecarText("skills_featured"),
            action: canImport ? KitAction(label: sidecarText("skills_link"), systemImage: "link", run: onLink) : nil
        ) {
            // the person's own stand first, whatever the release's own read says
            if let screen, !screen.imports.isEmpty || screen.importsShown.canRetry {
                imports(screen)
            }
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(empty: sidecarText("skills_none"), failed: BotReviewWords.loadFailed),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    release(screen)
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .onChange(of: query) { controller?.search($0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            if !query.isEmpty {
                controller?.search(query)
            }
        }
    }

    /// Not before it is known whether anyone can.
    private var canImport: Bool {
        guard let screen else { return false }
        return screen.shown.body != .skeleton && !screen.isNotYet
    }

    private func imports(_ screen: BotSkillsScreen) -> some View {
        KitSection(title: sidecarText("skills_mine")) {
            KitRead(
                shown: screen.importsShown,
                words: .page(empty: "", failed: sidecarText("skills_imports_failed")),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.retry() }
            ) {
                KitRows(rows: screen.imports) { item in
                    BotSkillImportRow(item: item, isSelected: besideId == "i" + item.id) { onImport(item) }
                }
            }
        }
    }

    @ViewBuilder
    private func release(_ screen: BotSkillsScreen) -> some View {
        if screen.isNotYet {
            KitPageNote(BotReviewWords.notYet)
        } else if screen.imports.isEmpty {
            // who has some already knows what they are
            KitPageNote(sidecarText("skills_intro"))
        }
        KitSection { KitSearch(text: $query, label: sidecarText("skills_search")) }
        if screen.matchCount == 0 {
            KitSection {
                KitMessage(text: noneFound(screen), isInCard: true)
            }
        }
        ForEach(screen.categories) { category in
            KitSection(title: BotSkillWords.category(category.id)) {
                KitRows(rows: category.skills) { skill in
                    KitRow(
                        title: skill.name, supporting: skill.summary, end: end(skill),
                        isSelected: besideId == "s" + skill.id
                    ) { onSkill(skill) }
                }
            }
        }
        KitPageNote(sidecarText("skills_folder"))
        if let shown = screen.libraryShown {
            library(screen, shown)
        }
    }

    /// Of the release alone where the library, under it, may have some.
    private func noneFound(_ screen: BotSkillsScreen) -> String {
        let search = sidecarName(screen.search)
        return screen.libraryShown == nil
            ? sidecarText("search_none_found", search) : sidecarText("skills_none_found", search)
    }

    /// Under the note that URnetwork chose the ones over it, which is not so of
    /// these.
    private func library(_ screen: BotSkillsScreen, _ shown: KitShown) -> some View {
        KitSection(title: sidecarText("skill_library_from")) {
            KitRead(
                shown: shown,
                words: .page(
                    empty: sidecarText("search_none_found", sidecarName(screen.search)),
                    failed: sidecarText("skill_library_alone_unread")
                ),
                skeletonCount: 3,
                isInCard: true,
                onRetry: { controller?.retry() }
            ) {
                KitRows(rows: screen.library) { skill in
                    BotLibrarySkillRow(skill: skill, onGet: controller.map { controller in { controller.get(skill) } })
                }
            }
        }
    }

    private func end(_ skill: BotSkill) -> KitEnd {
        if skill.hasUpdate {
            return .chip(sidecarText("skills_update_available"), .info)
        }
        if skill.isImported {
            return .go(sidecarText("programs_imported"))
        }
        // 0 is no price to tell, not one of nothing
        if screen?.isNotYet == true || skill.pricePerHourNanoUsd == 0 {
            return .go()
        }
        return .go(BotSkillWords.perHour(skill.pricePerHourNanoUsd))
    }
}

/// One of SkillHub's: what its author says of it, whole, since the person has
/// nothing else to go by, and Get, or that they have it.
private struct BotLibrarySkillRow: View {
    let skill: BotSkillsScreen.LibrarySkill
    let onGet: (() -> Void)?

    var body: some View {
        let problem = SkillsWords.problem(skill.errorId, skill.errorText)
        KitRow(title: skill.name, supporting: SkillsWords.about(skill), end: end, isWhole: true)
            .kitOnChange(of: problem) { problem in
                if let problem {
                    KitAnnouncement.say(problem)
                }
            }
    }

    private var end: KitEnd {
        if skill.isOwned {
            return .value(sidecarText("skill_library_owned"))
        }
        if skill.isGetting {
            return .busy
        }
        return .act(KitAction(label: sidecarText("skills_get"), isEnabled: onGet != nil) { onGet?() })
    }
}

/// One import: where it stands, what is new, and what it spent.
struct BotSkillImportRow: View {
    let item: BotSkillImport
    var isSelected = false
    let onOpen: () -> Void

    var body: some View {
        KitRow(
            title: item.name,
            supporting: KitRules.facts([
                item.warning == nil ? nil : sidecarText("skills_withdrawn"),
                item.hasUpdate ? sidecarText("skills_update_available") : nil,
                [sidecarText("skills_spent"), KitMoney.text(nanoUsd: item.spentNanoUsd, form: .balance)]
                    .joined(separator: " "),
            ]),
            end: end,
            isSelected: isSelected,
            action: onOpen
        )
    }

    private var end: KitEnd {
        let word = BotSkillWords.phase(item.phaseId)
        if item.warning != nil {
            return .chip(word, .danger)
        }
        guard let dot = BotSkillWords.dot(item.phaseId) else { return .go(word) }
        return .status(dot, word)
    }
}

// MARK: what the pages of skills draw alike

/// Names, each with its text: commands, or sites and why they are read.
struct BotSkillFacts: View {
    let title: String
    let facts: [BotSkillFact]

    var body: some View {
        if !facts.isEmpty {
            KitSection(title: title) {
                KitGroup {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                        KitRow(title: fact.name, supporting: fact.text.isEmpty ? nil : fact.text, isWhole: true)
                    }
                }
            }
        }
    }
}

/// Each licence with what it asks to be shown, whole.
struct BotSkillLicences: View {
    let licences: [BotSkillLicence]

    var body: some View {
        if !licences.isEmpty {
            KitSection(title: sidecarText("skills_licence")) {
                KitGroup {
                    ForEach(Array(licences.enumerated()), id: \.offset) { _, licence in
                        KitRow(
                            title: licence.licence,
                            supporting: KitRules.facts([
                                licence.folder == "." ? nil : licence.folder,
                                licence.before.isEmpty
                                    ? nil : sidecarText("skills_before", sidecarName(licence.before)),
                                licence.attribution,
                                licence.notice,
                            ]),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}

/// What it runs on, and what it may reach.
struct BotSkillRunRows: View {
    let runs: BotSkillRuns

    var body: some View {
        KitRow(
            title: sidecarText("bot_run_models_title"),
            supporting: KitRules.facts([
                runs.harness, runs.harness == "claude" ? sidecarText("skills_claude") : nil,
            ]),
            end: .value(runs.model),
            isWhole: true
        )
        KitRow(title: sidecarText("skills_size"), end: .value(runs.size), isWhole: true)
        BotSkillSitesRow(runs: runs)
        if !runs.variables.isEmpty {
            KitRow(
                title: sidecarText("skills_variables"),
                supporting: runs.variables.map { sidecarAddress($0.name + "=" + $0.text) }.joined(separator: "\n")
            )
        }
        if !runs.repository.isEmpty {
            KitRow(
                title: sidecarText("programs_repository"), end: .value(sidecarAddress(runs.repository)), isWhole: true
            )
        }
        KitRow(
            title: sidecarText("skills_idle"),
            end: .value(BotWorkWords.duration(seconds: Int64(runs.idleStopMinutes) * 60)), isWhole: true
        )
        KitRow(title: sidecarText("skills_setup_minutes"), end: .value(runs.setupMinutes.formatted()), isWhole: true)
    }
}

struct BotSkillSitesRow: View {
    let runs: BotSkillRuns

    var body: some View {
        KitRow(
            title: sidecarText("skills_runtime"),
            supporting: runs.hosts.isEmpty ? nil : BotScheduleWords.list(runs.hosts),
            end: BotSkillWords.egress(runs.egress).map { .value($0) } ?? .none,
            isWhole: true
        )
    }
}

/// The machine by the hour, the model by the token, and the most a month: each
/// its own price.
struct BotSkillPrices: View {
    let preview: BotSkillPreview

    var body: some View {
        let offer = preview.offer
        KitSection(title: sidecarText("programs_budget")) {
            KitGroup {
                KitRow(
                    title: BotSkillWords.perHour(offer.pricePerHourNanoUsd),
                    supporting: [
                        sidecarText("skills_hour"), KitRules.facts([offer.provider, offer.label]) ?? "",
                    ].joined(separator: "\n"),
                    isWhole: true
                )
                KitRow(
                    title: offer.model,
                    supporting: KitRules.facts([
                        sidecarText(
                            "skills_model_price",
                            KitMoney.text(nanoUsd: offer.inputNanoUsd, form: .price),
                            KitMoney.text(nanoUsd: offer.outputNanoUsd, form: .price)
                        ),
                        offer.cachedNanoUsd == 0 ? nil : [
                            sidecarText("skills_cached"), KitMoney.text(nanoUsd: offer.cachedNanoUsd, form: .price),
                        ].joined(separator: " "),
                    ]),
                    isWhole: true
                )
                KitRow(
                    title: sidecarText("skills_limit"),
                    end: .value(KitMoney.text(nanoUsd: preview.runs.monthNanoUsd, form: .exact)), isWhole: true
                )
            }
        }
    }
}

enum BotSkillWords {
    /// Whether an act on an import waits until all it does was on the screen
    /// (decision 1155): what takes in or keeps another's words does. Stopping,
    /// removing, trying again and a higher limit don't.
    static func waits(actId: String) -> Bool {
        switch actId {
        case SdkSidecarSkillActStop, SdkSidecarSkillActRemove, SdkSidecarSkillActRetry, SdkSidecarSkillActRaise:
            return false
        default:
            return true
        }
    }

    /// "$0.12 an hour", a price and not a balance.
    static func perHour(_ nanoUsd: Int64) -> String {
        sidecarText("skills_an_hour", KitMoney.text(nanoUsd: nanoUsd, form: .price))
    }

    /// One of the release's five; another keeps the release's own word.
    static func category(_ name: String) -> String {
        switch name {
        case "Engineering": return sidecarText("skills_category_engineering")
        case "Apps and media": return sidecarText("skills_category_media")
        case "Documents and data": return sidecarText("skills_category_data")
        case "Business and writing": return sidecarText("skills_category_writing")
        case "Infrastructure and security": return sidecarText("skills_category_security")
        default: return name
        }
    }

    /// Where an import stands.
    static func phase(_ phaseId: String) -> String {
        switch phaseId {
        case SdkSidecarSkillPhaseApproval: return sidecarText("bot_run_approval_title")
        case SdkSidecarSkillPhaseFetch: return sidecarText("skills_phase_fetch")
        case SdkSidecarSkillPhaseSetup, SdkSidecarSkillPhaseInstall: return sidecarText("skills_phase_setup")
        case SdkSidecarSkillPhaseSnapshot: return sidecarText("skills_phase_snapshot")
        case SdkSidecarSkillPhaseReady: return sidecarText("bot_harnesses_ready")
        case SdkSidecarSkillPhaseRunning: return sidecarText("programs_section_running")
        case SdkSidecarSkillPhaseWaking: return sidecarText("skills_phase_waking")
        case SdkSidecarSkillPhaseStopping: return sidecarText("skills_phase_stopping")
        case SdkSidecarSkillPhaseStopped: return sidecarText("program_status_stopped")
        case SdkSidecarSkillPhaseFailed: return sidecarText("program_status_failed")
        default: return sidecarText("templates_unavailable")
        }
    }

    static func dot(_ phaseId: String) -> KitDot? {
        switch phaseId {
        case SdkSidecarSkillPhaseRunning: return .working
        case SdkSidecarSkillPhaseReady: return .good
        case SdkSidecarSkillPhaseFailed: return .failed
        case SdkSidecarSkillPhaseStopped: return .idle
        case SdkSidecarSkillPhaseApproval, SdkSidecarSkillPhaseFetch, SdkSidecarSkillPhaseSetup,
             SdkSidecarSkillPhaseInstall, SdkSidecarSkillPhaseSnapshot, SdkSidecarSkillPhaseWaking,
             SdkSidecarSkillPhaseStopping:
            return .waiting
        default: return nil
        }
    }

    /// Which sites it may use, in a word; nil where they are listed beside it.
    static func egress(_ egressId: String) -> String? {
        switch egressId {
        case "hosts": return nil
        case "none": return String(localized: "None")
        case "default": return sidecarText("models_default")
        default: return egressId
        }
    }

    /// What a source calls its parts; a kind this app has no word for keeps
    /// the source's own.
    static func kind(_ kindId: String) -> String {
        switch kindId {
        case "skill": return sidecarText("skills_kind_skills")
        case "plugin": return sidecarText("skills_kind_plugins")
        case "setup": return sidecarText("skills_kind_setup")
        case "hooks": return sidecarText("skills_kind_hooks")
        case "server": return sidecarText("skills_kind_servers")
        case "commands": return sidecarText("skills_commands")
        case "file": return sidecarText("templates_new_files")
        default: return kindId
        }
    }

    /// The name of a value that can be typed, or that an update changes.
    static func field(_ fieldId: String) -> String {
        switch fieldId {
        case SdkSidecarSkillFieldName: return String(localized: "Name")
        case SdkSidecarSkillFieldHarness: return sidecarText("skills_harness")
        case SdkSidecarSkillFieldModel: return sidecarText("bot_run_models_title")
        case SdkSidecarSkillFieldSize: return sidecarText("skills_size")
        case SdkSidecarSkillFieldSetupHosts: return sidecarText("skills_setup")
        case SdkSidecarSkillFieldEgress: return sidecarText("skills_egress")
        case SdkSidecarSkillFieldRuntimeHosts: return sidecarText("skills_runtime")
        case SdkSidecarSkillFieldEnv: return sidecarText("skills_variables")
        case SdkSidecarSkillFieldRepository: return sidecarText("programs_repository")
        case SdkSidecarSkillFieldIdleStop: return sidecarText("skills_idle")
        case SdkSidecarSkillFieldSetupMinutes: return sidecarText("skills_setup_minutes")
        case SdkSidecarSkillFieldBudget: return sidecarText("skills_limit")
        case SdkSidecarSkillChangePrice: return sidecarText("skills_hour")
        case SdkSidecarSkillChangeCommit: return sidecarText("skills_commit")
        default: return fieldId
        }
    }

    /// A price comes as a count of nano-dollars, all else as its own text.
    static func value(_ fieldId: String, _ value: String) -> String {
        guard fieldId == SdkSidecarSkillChangePrice, let nanoUsd = Int64(value) else { return value }
        return perHour(nanoUsd)
    }

    /// A day as the person's calendar writes it; what is no day keeps its own
    /// words.
    static func day(_ date: String) -> String { BotDayTime.words(day: date) ?? date }

    /// Why a skill was taken back, what to do about it, and when, each its own
    /// line.
    static func warning(_ warning: BotSkillWarning) -> String {
        [
            warning.reason, warning.advice,
            KitRules.facts([warning.date.isEmpty ? nil : day(warning.date), sidecarAddress(warning.commit)]) ?? "",
        ].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
