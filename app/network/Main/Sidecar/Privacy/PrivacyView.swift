//
//  PrivacyView.swift
//  URnetwork
//
//  Settings > Privacy (DESIGN-UI T40, T41): the secrets that were found in
//  runs, and the ones that the person saved. Once either list is long, each has
//  a page of its own.
//

import SwiftUI
import URnetworkSdk

struct PrivacyView: View {
    let open: SidecarAccountOpen

    var body: some View {
        PrivacyPages(onErase: { open(.privacy(.erase($0))) }) { screen, controller, onOpen in
            PrivacyList(
                screen: screen, controller: controller, onList: { open(.privacy($0)) }, onOpen: onOpen,
                onConnect: { open(.connectedServices(.home)) }
            )
        }
    }
}

/// One of the two lists, long or beside a long one.
struct PrivacyListView: View {
    let isSaved: Bool
    let open: SidecarAccountOpen

    var body: some View {
        PrivacyPages(onErase: { open(.privacy(.erase($0))) }) { screen, controller, onOpen in
            PrivacyLongList(
                isSaved: isSaved, screen: screen, controller: controller, onOpen: onOpen,
                onConnect: { open(.connectedServices(.home)) }
            )
        }
    }
}

/// A list, and the entry or the saved secret that was opened from it.
private struct PrivacyPages<Content: View>: View {
    let onErase: (RecordEraseTarget) -> Void
    @ViewBuilder let content: (PrivacyScreen, PrivacyController?, @escaping (String) -> Void) -> Content

    var body: some View {
        SidecarDetailScreen(
            open: PrivacyController.init,
            // an entry, a saved secret or a flagged entry of the Team's, by its key
            detailId: { screen, openKey in
                let isHere = screen.entries.contains { $0.id == openKey } || screen.saved.contains { $0.id == openKey }
                    || screen.teamFlags.contains { $0.id == openKey }
                return isHere ? openKey : nil
            }
        ) { screen, controller, open in
            content(screen ?? PrivacyScreen(), controller) { open($0) }
        } detail: { screen, openKey, controller in
            if let entry = screen.entries.first(where: { $0.id == openKey }) {
                PrivacyEntryPage(entry: entry, screen: screen, controller: controller)
            } else if let secret = screen.saved.first(where: { $0.id == openKey }) {
                SavedSecretPage(secret: secret, screen: screen, controller: controller)
            } else if let flag = screen.teamFlags.first(where: { $0.id == openKey }) {
                PrivacyTeamFlagPage(flag: flag, onErase: onErase)
            }
        }
    }
}

private struct PrivacyList: View {
    let screen: PrivacyScreen
    let controller: PrivacyController?
    /// opens the page of one of the two lists, or the one that erases
    let onList: (PrivacyRoute) -> Void
    let onOpen: (String) -> Void
    /// the page of the connected services
    let onConnect: () -> Void

    @State private var isSaving = false

    var body: some View {
        KitScreen(title: sidecarText("private_title")) {
            // what is still to be done, in full: an earlier copy is never said
            // to be gone
            ForEach(PrivacyWords.reach(screen.reach), id: \.self) { KitPageNote($0) }
            KitPageNote(screen.leavesCommits ? sidecarText("private_commits") : nil)
            KitPageNote(screen.isDeviceOnly ? sidecarText("private_local") : nil)
            KitPageNote(screen.isRewritePending ? sidecarText("private_copies") : nil)
            KitPageNote(screen.isRescanPending ? sidecarText("private_rescan") : nil)
            ForEach(PrivacyWords.team(screen), id: \.self) { KitPageNote($0) }
            // the device's prompt for its key stops the page for a moment, and
            // what is read again then leaves the key's question open
            if SidecarPresenceKeys.isSupported {
                ApprovalKeySection()
            }
            if screen.isLoading {
                KitSection { KitSkeleton(count: 4) }
            } else if screen.isSplit {
                lists
            } else {
                found
                saved
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("record_erase_title"), end: .go(), action: { onList(.erase(.find)) }
                    )
                }
            }
            PrivacyTeamFlagSection(screen: screen, onOpen: onOpen)
        }
        .modifier(SecretSaveOpening(
            isOpen: $isSaving, onChanged: { controller?.refresh() }, onConnect: onConnect
        ))
    }

    private var saveRow: some View {
        KitRow(title: sidecarText("private_save_title"), end: .go(), action: { isSaving = true })
    }

    /// A list that couldn't be read says so in its row's place.
    @ViewBuilder
    private var lists: some View {
        if screen.areEntriesUnavailable {
            found
        }
        KitSection {
            KitGroup {
                if !screen.areEntriesUnavailable {
                    KitRow(
                        title: sidecarText("private_redacted"),
                        supporting: screen.questionCount == 0
                            ? nil : sidecarText("private_questions", screen.questionCount),
                        end: .go(screen.entryCount.formatted()),
                        action: { onList(.redacted) }
                    )
                }
                if !screen.isSavedUnavailable {
                    KitRow(
                        title: sidecarText("private_saved"),
                        end: .go(screen.savedCount.formatted()),
                        action: { onList(.saved) }
                    )
                    saveRow
                }
            }
        }
        if screen.isSavedUnavailable {
            saved
        }
    }

    private var found: some View {
        KitSection(title: sidecarText("private_redacted")) {
            if screen.areEntriesUnavailable {
                PrivacyUnavailable(screen: screen, controller: controller)
            } else if screen.entries.isEmpty {
                KitMessage(text: sidecarText("private_none"), isInCard: true)
            } else {
                KitRows(rows: screen.entries) { PrivacyEntryRow(entry: $0, onOpen: onOpen) }
            }
        }
    }

    private var saved: some View {
        KitSection(title: sidecarText("private_saved")) {
            if screen.isSavedUnavailable {
                PrivacyUnavailable(screen: screen, controller: controller)
            } else if screen.saved.isEmpty {
                KitMessage(text: sidecarText("private_saved_none"), isInCard: true)
            } else {
                KitRows(rows: screen.saved) { SavedSecretRow(secret: $0, onOpen: onOpen) }
            }
            if !screen.isSavedUnavailable {
                KitGroup { saveRow }
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
    }
}

/// One list on its own page: in groups past twelve rows, and past a hundred
/// with a search over it, and how many there are of each kind.
private struct PrivacyLongList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let isSaved: Bool
    let screen: PrivacyScreen
    let controller: PrivacyController?
    let onOpen: (String) -> Void
    let onConnect: () -> Void

    @State private var isSaving = false
    @State private var query = ""
    /// the kind that the person chose to see alone, "" for none
    @State private var chosenId = ""

    private struct Narrowed: Equatable {
        let text: String
        let sectionId: String
        let controller: ObjectIdentifier?
    }

    var body: some View {
        let total = isSaved ? screen.savedCount : screen.entryCount
        let sectionId = PrivacyWords.section(chosenId, of: screen)
        KitScreen(title: isSaved ? sidecarText("private_saved") : sidecarText("private_redacted")) {
            // what narrows a list never goes before what it hides is back
            if KitRules.tier(count: total) == .large || !query.isEmpty || !sectionId.isEmpty {
                KitSection {
                    if !isSaved {
                        KitCounts(counts: PrivacyWords.counts(screen), selected: sectionId.isEmpty ? [] : [sectionId]) {
                            chosenId = $0 == sectionId ? "" : $0
                        }
                        .padding(.bottom, KitSpace.gap(.tight))
                    }
                    KitSearch(text: $query, label: sidecarText("burner_search_title"))
                }
            }
            if isSaved && !screen.isLoading && !screen.isSavedUnavailable {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("private_save_title"), end: .go(), action: { isSaving = true })
                    }
                }
            }
            if screen.isLoading {
                KitSection { KitSkeleton(count: 4) }
            } else if isSaved ? screen.isSavedUnavailable : screen.areEntriesUnavailable {
                KitSection { PrivacyUnavailable(screen: screen, controller: controller) }
            } else if isSaved ? screen.saved.isEmpty : screen.entries.isEmpty {
                KitSection { KitMessage(text: PrivacyWords.nothing(isSaved: isSaved, total: total), isInCard: true) }
            } else if isSaved {
                let isShort = KitRules.tier(count: total) == .small
                KitFolds(
                    groups: PrivacyWords.groups(screen.saved), totalCount: total, selectedId: besideId,
                    isPlainWhenSmall: true
                ) { SavedSecretRow(secret: $0, isUnderDestination: !isShort, onOpen: onOpen) }
            } else {
                KitFolds(
                    groups: PrivacyWords.groups(screen.entries), totalCount: total, selectedId: besideId,
                    isPlainWhenSmall: true
                ) { PrivacyEntryRow(entry: $0, onOpen: onOpen) }
            }
        }
        // a controller that is opened anew shows every row
        .kitOnChange(of: Narrowed(
            text: query, sectionId: sectionId, controller: controller.map { ObjectIdentifier($0) }
        )) { controller?.narrow(text: $0.text, sectionId: $0.sectionId) }
        .modifier(SecretSaveOpening(
            isOpen: $isSaving, onChanged: { controller?.refresh() }, onConnect: onConnect
        ))
    }
}

private struct PrivacyUnavailable: View {
    let screen: PrivacyScreen
    let controller: PrivacyController?

    var body: some View {
        KitMessage(
            text: sidecarText("sidecar_state_unavailable"),
            action: KitAction(label: String(localized: "Retry"), isEnabled: !screen.isBusy) { controller?.refresh() },
            isInCard: true
        )
    }
}

private struct PrivacyEntryRow: View {
    @Environment(\.sidecarBesideId) private var besideId

    let entry: PrivacyScreen.Entry
    let onOpen: (String) -> Void

    var body: some View {
        KitRow(
            title: KitRules.facts([PrivacyWords.name(entry), entry.tail]) ?? "",
            supporting: KitRules.facts([entry.place, entry.run, entry.foundAt.map { sidecarWhen($0) }]),
            end: end,
            isSelected: entry.id == besideId,
            action: { onOpen(entry.id) }
        )
    }

    private var end: KitEnd {
        if entry.isQuestion {
            return .chip(sidecarText("other_device_review"), .caution)
        }
        return .go(entry.isKept ? sidecarText("private_kept") : nil)
    }
}

private struct SavedSecretRow: View {
    @Environment(\.sidecarBesideId) private var besideId

    let secret: PrivacyScreen.Saved
    /// its group says where it is used
    var isUnderDestination = false
    let onOpen: (String) -> Void

    var body: some View {
        KitRow(
            title: secret.label,
            supporting: isUnderDestination ? nil : sidecarAddress(secret.destination),
            end: .go(),
            isSelected: secret.id == besideId,
            action: { onOpen(secret.id) }
        )
    }
}

/// One secret that was found: where, who may have a copy, and the decision.
private struct PrivacyEntryPage: View {
    let entry: PrivacyScreen.Entry
    let screen: PrivacyScreen
    let controller: PrivacyController?

    var body: some View {
        KitScreen(
            title: PrivacyWords.name(entry),
            menu: entry.canRedactAll
                ? [KitAction(label: sidecarText("private_redact_all")) { decide(keep: false, all: true) }]
                : []
        ) {
            if entry.isQuestion && entry.isRedactAdvised {
                KitPageNote("\(sidecarText("private_recommended")): \(sidecarText("private_redact"))")
            }
            KitPageNote(entry.leavesCommits ? sidecarText("private_commits") : nil)
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            if !entry.copies.isEmpty {
                KitSection(
                    title: sidecarText("private_recipients"),
                    note: entry.copies.contains(where: \.isExposed) ? sidecarText("private_sent") : nil
                ) {
                    KitGroup {
                        ForEach(Array(entry.copies.enumerated()), id: \.offset) { _, copy in
                            KitRow(
                                title: PrivacyWords.who(copy),
                                supporting: copy.at.map { sidecarWhen($0) },
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: entry.isQuestion || entry.isKept) { foot }
    }

    /// The sdk says which of the two there are; while it is busy, neither. What
    /// was kept can still be redacted.
    @ViewBuilder
    private var foot: some View {
        let keep = KitAction(label: sidecarText("private_keep"), isEnabled: entry.canKeep) { decide(keep: true) }
        let redact = KitAction(label: sidecarText("private_redact"), isEnabled: entry.canRedact) { decide(keep: false) }
        if entry.isKept {
            KitButton(action: redact, isFullWidth: true, isBusy: screen.isBusy)
        } else if screen.isBusy || entry.canKeep && entry.canRedact {
            KitButtonPair(secondary: keep, primary: redact, isBusy: screen.isBusy)
        } else if entry.canRedact {
            KitButton(action: redact, weight: .primary, isFullWidth: true)
        } else if entry.canKeep {
            KitButton(action: keep, isFullWidth: true)
        }
    }

    private func decide(keep: Bool, all: Bool = false) {
        controller?.decide(entry, keep: keep, all: all, version: screen.version)
    }

    private var facts: [KitFact] {
        var facts: [KitFact] = []
        if !entry.tail.isEmpty {
            facts.append(KitFact(label: sidecarText("private_ends_with"), value: sidecarAddress(entry.tail)))
        }
        if !entry.maskedContext.isEmpty {
            facts.append(KitFact(label: sidecarText("private_context"), value: entry.maskedContext))
        }
        if !entry.place.isEmpty {
            facts.append(KitFact(label: sidecarText("private_found_in"), value: entry.place))
        }
        if !entry.run.isEmpty {
            facts.append(KitFact(label: sidecarText("bot_wait_holds_run"), value: entry.run))
        }
        if let foundAt = entry.foundAt {
            facts.append(KitFact(label: sidecarText("private_found_at"), value: sidecarWhen(foundAt)))
        }
        if !entry.isQuestion {
            let decision = entry.isKept ? sidecarText("private_kept") : sidecarText("private_redacted")
            facts.append(KitFact(
                label: sidecarText("private_decision"),
                value: KitRules.facts([decision, entry.decidedBy, entry.decidedAt.map { sidecarWhen($0) }]) ?? ""
            ))
        }
        return facts
    }
}

/// A secret the person saved: where it is used, and erasing it.
private struct SavedSecretPage: View {
    let secret: PrivacyScreen.Saved
    let screen: PrivacyScreen
    let controller: PrivacyController?

    @State private var confirmation: KitConfirmation?

    var body: some View {
        KitScreen(title: secret.label) {
            KitSection {
                KitGroup {
                    KitFacts(facts: [
                        KitFact(label: sidecarText("bridge_destination"), value: sidecarAddress(secret.destination)),
                    ])
                }
            }
            KitPageNote(KitRules.facts([
                secret.savedAt.map { sidecarText("private_saved_at", sidecarWhen($0)) },
                secret.usedAt.map { sidecarText("private_used_at", sidecarWhen($0)) },
            ]))
        }
        .kitFoot(isShown: secret.canErase || screen.isBusy) {
            KitButton(
                action: KitAction(
                    label: sidecarText("private_erase"), isDanger: true, isEnabled: secret.canErase, run: ask
                ),
                isFullWidth: true,
                isBusy: screen.isBusy
            )
        }
        .kitConfirmation($confirmation)
    }

    private func ask() {
        // the yes is of the reading the person saw
        let secret = secret
        let version = screen.version
        confirmation = KitConfirmation(
            title: sidecarText("private_erase_check"),
            message: "\(secret.label)\n\(secret.destination)",
            action: KitAction(label: sidecarText("private_erase"), isDanger: true) {
                controller?.erase(secret, version: version)
            }
        )
    }
}

// MARK: saving a secret

/// The sheet over one of the two pages that saves a secret.
private struct SecretSaveOpening: ViewModifier {
    @Binding var isOpen: Bool
    /// the list under it reads again
    let onChanged: () -> Void
    let onConnect: () -> Void

    func body(content: Content) -> some View {
        content.signedInSheet(isPresented: $isOpen) {
            SidecarScreen(open: SecretSaveController.init) { screen, controller in
                SecretSaveSheet(
                    screen: screen ?? SecretSaveScreen(), controller: controller, onChanged: onChanged,
                    onConnect: {
                        isOpen = false
                        onConnect()
                    },
                    onClose: { isOpen = false }
                )
            }
        }
    }
}

/// One secret for one address of a connected service (T41).
private struct SecretSaveSheet: View {
    @Environment(\.presentationActive) private var presentationActive
    /// in no saved state, and gone with the sheet
    @StateObject private var entry = SecretEntry()

    let screen: SecretSaveScreen
    let controller: SecretSaveController?
    let onChanged: () -> Void
    let onConnect: () -> Void
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("private_save_title")) {
            KitPageNote(sidecarText("private_save_intro"))
            places
            BotFormField(
                label: String(localized: "Name"), value: screen.name, kind: .name,
                note: PrivacyWords.name(error: screen.nameErrorId, count: screen.nameCharacterCount) == nil
                    ? sidecarText("private_save_name_line") : nil,
                isEnabled: !screen.isSaving
            ) { controller?.setName($0) }
                .padding(.top, KitSpace.gap(.block))
            if let wrong = PrivacyWords.name(error: screen.nameErrorId, count: screen.nameCharacterCount) {
                KitNote(text: wrong, tone: .danger)
                    .onAppear { KitAnnouncement.say(wrong) }
            }
            SecretField(
                label: sidecarText("private_secret"), entry: entry,
                note: sidecarText("private_save_value_line"), isEnabled: !screen.isSaving
            )
            .padding(.top, KitSpace.gap(.block))
            KitPageNote(sidecarText("private_save_redacted"))
            KitOutcome(PrivacyWords.saveFailed(screen.errorId))
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !screen.isSaving, run: onClose),
                primary: KitAction(
                    label: String(localized: "Save"),
                    isEnabled: screen.canSave && !entry.isEmpty && controller != nil
                ) { controller?.save(entry.take()) },
                isBusy: screen.isSaving
            )
        }
        .secretForm()
        .sheetWaits(screen.isSaving)
        // left for another app, or closed: the value goes
        .onChange(of: presentationActive) { isActive in
            if !isActive {
                entry.clear()
            }
        }
        .onDisappear { entry.clear() }
        .onChange(of: screen.isSaved) { isSaved in
            guard isSaved else { return }
            onChanged()
            onClose()
        }
        // it may be in the list under this sheet
        .onChange(of: screen.errorId) { errorId in
            if errorId == SdkSidecarSecretSaveErrorUnsure {
                onChanged()
            }
        }
    }

    private var places: some View {
        KitSection(title: sidecarText("private_save_place")) {
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("private_save_no_place"), failed: sidecarText("sidecar_state_unavailable"),
                    emptyAction: KitAction(label: sidecarText("settings_connected_services"), run: onConnect)
                ),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                KitGroup {
                    ForEach(screen.places) { place in
                        KitRow(
                            title: sidecarName(place.label),
                            supporting: PrivacyWords.address(place),
                            end: .choice(isChosen: place.isChosen),
                            isEnabled: !screen.isSaving,
                            isWhole: true,
                            action: { controller?.choose(place) }
                        )
                    }
                }
            }
        }
    }
}

enum PrivacyWords {
    /// The address, and under it why to read it twice.
    static func address(_ place: SecretSaveScreen.Place) -> String {
        [sidecarAddress(place.address), HumanInputForm.address(flagId: place.flagId)]
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// What is wrong with the name, nil for nothing.
    static func name(error: String, count: Int) -> String? {
        switch error {
        case SdkSidecarSecretSaveNameCharacters:
            return sidecarText("private_save_name_characters", count.formatted())
        case SdkSidecarSecretSaveNameTaken: return sidecarText("private_save_name_taken")
        default: return nil
        }
    }

    /// Why the last press saved nothing, nil for none.
    static func saveFailed(_ errorId: String) -> String? {
        switch errorId {
        case "": return nil
        case SdkSidecarSecretSaveErrorValue: return sidecarText("private_save_value_wrong")
        case SdkSidecarSecretSaveErrorPlace: return sidecarText("private_save_place_gone")
        case SdkSidecarSecretSaveErrorUnsure: return sidecarText("private_save_unsure")
        default: return sidecarText("private_save_failed")
        }
    }

    /// What the redaction just made didn't reach: what left the history before
    /// it, the exports, and who was sent the value.
    static func reach(_ reach: PrivacyScreen.Reach) -> [String] {
        [
            reach.isUnreached ? sidecarText("private_unreached") : nil,
            0 < reach.exportCount ? sidecarText("private_exports_hold", reach.exportCount) : nil,
            reach.hasNeverLeft ? sidecarText("private_never_left") : nil,
        ].compactMap { $0 } + reach.copies.map(BotPrivacyWords.copy)
    }

    /// The Team is said to have been told only once every notice went out.
    static func team(_ screen: PrivacyScreen) -> [String] {
        [
            screen.isTeamDeliveryPending
                ? sidecarText("private_team_pending")
                : 0 < screen.teamNoticeCount ? sidecarText("private_team_told", screen.teamNoticeCount) : nil,
            0 < screen.teamFlagCount ? sidecarText("private_team_flagged", screen.teamFlagCount) : nil,
        ].compactMap { $0 }
    }

    /// The kinds of what was found, in the order of the list.
    static func counts(_ screen: PrivacyScreen) -> [KitCount<String>] {
        [
            KitCount(
                id: SdkSidecarPrivacySectionQuestions, label: sidecarText("programs_group_needs_you"),
                count: screen.questionCount, tone: .caution
            ),
            KitCount(
                id: SdkSidecarPrivacySectionDecided, label: sidecarText("private_redacted"),
                count: screen.decidedCount, tone: .good
            ),
            KitCount(id: SdkSidecarPrivacySectionKept, label: sidecarText("private_kept"), count: screen.keptCount),
        ]
    }

    /// The chosen kind, "" once nothing of it is left: its count is gone then,
    /// and with it the way to see the others again.
    static func section(_ chosenId: String, of screen: PrivacyScreen) -> String {
        counts(screen).contains { $0.id == chosenId && 0 < $0.count } ? chosenId : ""
    }

    static func groups(_ entries: [PrivacyScreen.Entry]) -> [KitFoldGroup<PrivacyScreen.Entry>] {
        let kinds = Dictionary(grouping: entries) { entry in
            entry.isQuestion
                ? SdkSidecarPrivacySectionQuestions
                : entry.isKept ? SdkSidecarPrivacySectionKept : SdkSidecarPrivacySectionDecided
        }
        return counts(PrivacyScreen()).map { kind in
            KitFoldGroup(
                id: kind.id, title: kind.label, rows: kinds[kind.id] ?? [],
                isUrgent: kind.id == SdkSidecarPrivacySectionQuestions
            )
        }
    }

    /// By where they are used, in the order in which each comes first.
    static func groups(_ saved: [PrivacyScreen.Saved]) -> [KitFoldGroup<PrivacyScreen.Saved>] {
        let held = Dictionary(grouping: saved, by: \.destination)
        var named = Set<String>()
        return saved.map(\.destination).filter { named.insert($0).inserted }.map { destination in
            KitFoldGroup(id: destination, title: sidecarAddress(destination), rows: held[destination] ?? [])
        }
    }

    /// Why a list is empty: a search that finds nothing is no empty list.
    static func nothing(isSaved: Bool, total: Int) -> String {
        guard total == 0 else { return sidecarText("bot_agents_no_match") }
        return isSaved ? sidecarText("private_saved_none") : sidecarText("private_none")
    }

    /// Who has a copy, and how they were seen: in words, and beside them the
    /// code of the evidence, which only this page has.
    static func who(_ copy: PrivacyScreen.Copy) -> String {
        KitRules.facts([
            copy.provider,
            copy.model,
            BotRunWords.seen(label: copy.label, isAlone: true),
            ["A1", "A2", "AP"].contains(copy.label) ? copy.label : nil,
        ]) ?? ""
    }

    static func name(_ entry: PrivacyScreen.Entry) -> String {
        entry.kind.isEmpty ? sidecarText("private_secret") : entry.kind
    }
}
