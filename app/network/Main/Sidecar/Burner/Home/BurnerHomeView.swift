//
//  BurnerHomeView.swift
//  URnetwork
//
//  The Burner tab's first page (DESIGN-UI B1, B2, B9): the person's inboxes,
//  groups and categories with their unread counts and live codes, and what
//  they start with before they have an address.
//

import SwiftUI
import URnetworkSdk

struct BurnerHomeView: View {
    let open: SidecarOpen<BurnerRoute>
    /// pairs this device with the one that has the mail
    let onPair: () -> Void

    var body: some View {
        SidecarScreen(open: BurnerHomeController.init) { home, controller in
            // what waits beside the home: in the Outbox, and in the mail records
            SidecarScreen(open: OutboxController.init) { outbox, _ in
                SidecarScreen(open: RecordsNeedController.init) { records, _ in
                    BurnerHomePage(
                        screen: home,
                        controller: controller,
                        outbox: outbox,
                        records: records,
                        open: open,
                        onPair: onPair
                    )
                }
            }
        }
    }
}

private struct BurnerHomePage: View {
    let screen: BurnerHomeScreen?
    let controller: BurnerHomeController?
    let outbox: OutboxScreen?
    let records: RecordsNeed?
    let open: SidecarOpen<BurnerRoute>
    let onPair: () -> Void

    @State private var filter = ""

    var body: some View {
        KitScreen(
            title: sidecarText("tab_burner"),
            action: records == nil ? nil : settings,
            primary: screen?.canWrite == true ? newMessage : nil
        ) {
            SidecarWarningLine(place: .burner)
            if let records, 0 < records.needCount {
                // a record that needs the person, before the mail it may lose
                KitSection {
                    KitAttention(
                        title: sidecarText("burner_records_fix_count", records.needCount.formatted()),
                        actions: [KitAction(label: sidecarText("burner_records_fix")) { open(.records) }]
                    )
                }
            }
            // of the logins and of the mail, which both begin here
            RemovedDeletionsRow(isSelected: open.selected == .removedDeletions) { open(.removedDeletions) }
            KitRead(
                shown: screen?.shown ?? .loading,
                words: burnerReadWords(
                    screen?.shown,
                    empty: sidecarText("burner_not_ready"),
                    failed: sidecarText("burner_unavailable")
                ),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    content(screen)
                }
            }
        }
        // the controller has the sheet: closing it withdraws what still waits
        .burnerSheet(screen?.newInbox == nil ? nil : screen, onClose: { controller?.closeNewInbox() }) { screen in
            if let inbox = screen.newInbox {
                BurnerNewInboxSheet(inbox: inbox, sendWhenApproved: screen.sendWhenApproved, controller: controller)
            }
        }
    }

    private var settings: KitAction {
        KitAction(label: sidecarText("burner_settings"), systemImage: "gearshape") { open(.records) }
    }

    private var newMessage: KitAction {
        KitAction(label: sidecarText("burner_new_message")) { open(.compose(from: "")) }
    }

    @ViewBuilder
    private func content(_ screen: BurnerHomeScreen) -> some View {
        switch screen.body {
        case SdkSidecarBurnerHomeOff:
            mailOff(screen)
        case SdkSidecarBurnerHomeElsewhere:
            KitSection {
                BurnerElsewhere(receiver: screen.receiver, onPair: onPair) { open(.indexer) }
            }
            indexerNotice(screen)
            fillRow
        case SdkSidecarBurnerHomeMail:
            mail(screen)
        default:
            // a body this build doesn't know isn't drawn as an empty mailbox
            KitMessage(text: sidecarText("burner_unavailable"))
        }
    }

    /// The mail is off for the network: what that means, the way on, and the
    /// logins the person saved, which stay theirs without any mail.
    @ViewBuilder
    private func mailOff(_ screen: BurnerHomeScreen) -> some View {
        let turnOn = records?.canTurnOn == true
            ? KitAction(label: sidecarText("burner_records_enable")) { open(.records) } : nil
        let isAlone = screen.loginCount == 0 && screen.addLoginKey.isEmpty && screen.loginsErrorId.isEmpty
        KitSection {
            if let rules = screen.rules {
                BurnerNetworkRulesCard(rules: rules) { controller?.turnOnRules() }
            } else if screen.isTurnedOff {
                turnedOff(isInCard: !isAlone)
            } else if screen.loginsNeedMail {
                KitAttention(
                    title: sidecarText("burner_mail_off"),
                    message: sidecarText("burner_mail_off_gives"),
                    actions: [turnOn].compactMap { $0 }
                )
            } else {
                KitMessage(text: sidecarText("burner_mail_off"), action: turnOn, isInCard: !isAlone)
            }
        }
        indexerNotice(screen)
        if KitRules.tier(count: screen.loginCount) != .small {
            search(screen, label: sidecarText("burner_search_title"))
        }
        if !screen.loginsErrorId.isEmpty {
            KitSection(title: sidecarText("burner_logins")) {
                loginsUnread(screen.loginsErrorId)
            }
        }
        logins(screen)
        if screen.logins.rows.isEmpty, 0 < screen.loginCount {
            KitSection {
                KitMessage(text: sidecarText("bot_agents_no_match"))
            }
        }
        fillRow
    }

    /// Passwords, passkeys, codes and addresses in other apps.
    private var fillRow: some View {
        FillRow(isSelected: open.selected == .fill) { open(.fill) }
    }

    /// Every member is told that a computer in a cloud receives the network's
    /// mail, whatever they have here themselves.
    @ViewBuilder
    private func indexerNotice(_ screen: BurnerHomeScreen) -> some View {
        if let notice = screen.indexerNotice {
            KitSection {
                IndexerNoticeCard(notice: notice, onOpen: { open(.indexer) }) { controller?.dismiss(notice) }
            }
        }
    }

    /// An Owner or Admin turned mail off for the whole network: said with the
    /// way on for who may, whether the network has addresses or not.
    @ViewBuilder
    private func turnedOff(isInCard: Bool) -> some View {
        let isOff = sidecarText("burner_mail_turned_off")
        if records?.canTurnOn == true {
            KitAttention(title: isOff, actions: [
                KitAction(label: sidecarText("burner_mail_turn_on_again")) { open(.records) }
            ])
        } else {
            // nothing is said of who may until the records say it
            let more = records.flatMap { RecordsWords.turnedOffMore(true, canTurnOn: $0.isTurningOn) }
            KitMessage(text: [isOff, more].compactMap { $0 }.joined(separator: " "), isInCard: isInCard)
        }
    }

    /// The logins no category holds, and every one while mail is off. Each
    /// opens on a page of its own.
    @ViewBuilder
    private func logins(_ screen: BurnerHomeScreen) -> some View {
        if !screen.logins.rows.isEmpty || (screen.loginCount == 0 && !screen.addLoginKey.isEmpty) {
            KitSection(
                title: sidecarText("burner_logins"),
                action: screen.addLoginKey.isEmpty ? nil : KitAction(label: sidecarText("burner_category_add_site")) {
                    open(.category(label: screen.addLoginKey, isAddingSite: true))
                }
            ) {
                KitRows(rows: screen.logins.rows) { login in
                    KitRow(
                        title: login.title,
                        supporting: BurnerHomeWords.line(login),
                        end: .go(),
                        isSelected: open.selected == .category(label: login.pageKey),
                        action: { open(.category(label: login.pageKey)) }
                    )
                }
                BurnerMore(edges: screen.logins.edges, count: screen.logins.rows.count) {
                    controller?.loadMoreLogins()
                }
            }
        }
    }

    /// Why the saved logins are not here. One this device may not read is not
    /// read by trying again.
    private func loginsUnread(_ errorId: String) -> some View {
        let isNotConsented = errorId == SdkSidecarMailErrorNotConsented
        return KitMessage(
            text: isNotConsented ? sidecarText("burner_logins_not_consented") : sidecarText("burner_logins_failed"),
            action: isNotConsented ? nil : KitAction(label: String(localized: "Retry")) { controller?.retry() },
            isInCard: true
        )
    }

    private func search(_ screen: BurnerHomeScreen, label: String) -> some View {
        KitSection {
            KitSearch(text: $filter, label: label)
                .onAppear { filter = screen.query }
                .onChange(of: filter) { query in
                    if query != screen.query {
                        controller?.search(query)
                    }
                }
        }
    }

    @ViewBuilder
    private func mail(_ screen: BurnerHomeScreen) -> some View {
        if let receiver = screen.receiver {
            BurnerReceiverLine(receiver: receiver)
                .padding(.top, KitSpace.gap(.tight))
        }
        if screen.isTurnedOff {
            KitSection {
                turnedOff(isInCard: true)
            }
        }
        indexerNotice(screen)
        if let startsAt = screen.startsAt {
            KitNote(text: RecordsWords.starts(startsAt))
                .padding(.top, KitSpace.gap(.tight))
        }
        if let rules = screen.rules {
            KitSection {
                BurnerNetworkRulesCard(rules: rules) { controller?.turnOnRules() }
            }
        }
        if let create = screen.create {
            KitSection {
                BurnerCreateAddress(form: create, sendWhenApproved: screen.sendWhenApproved, controller: controller)
            }
        }
        if screen.isStorageFull {
            KitSection {
                KitMessage(text: sidecarText("burner_storage_full"), isInCard: true)
            }
        }
        KitSection {
            top(screen)
        }
        // with neither, it isn't known yet whether the person has an address
        if screen.create != nil || screen.canAddInbox {
            // the first address is asked for above
            ComputeSuggestion(isBurner: true, isUsed: screen.canAddInbox, onStart: nil)
        }
        let count = screen.categoryCount + screen.inboxCount + screen.groupCount + screen.loginCount
        if KitRules.tier(count: count) == .large {
            search(screen, label: sidecarText("burner_filter_home"))
        }
        inboxes(screen)
        groups(screen)
        categories(screen)
        logins(screen)
        fillRow
    }

    private func top(_ screen: BurnerHomeScreen) -> some View {
        KitGroup {
            // before the first address there is nothing to search
            if screen.create == nil, screen.rules == nil || 0 < screen.inboxCount {
                KitRow(
                    title: sidecarText("burner_search_hint"),
                    action: { open(.search()) },
                    leading: { KitRowIcon(systemImage: "magnifyingglass") }
                )
            }
            // a message that waits for the person comes before their mail
            if let outbox, 0 < outbox.count {
                KitRow(
                    title: sidecarText("burner_outbox"),
                    supporting: OutboxWords.state(outbox.state),
                    end: .go(outbox.count.formatted()),
                    isSelected: open.selected == .outbox,
                    action: { open(.outbox) }
                )
            }
            indexer(screen)
        }
    }

    /// Whether an indexer receives the mail. Where none stands, mail waits for
    /// nobody, so the row says what to do; one whose state isn't known offers
    /// nothing but its page.
    private func indexer(_ screen: BurnerHomeScreen) -> some View {
        let isNone = screen.indexer == SdkSidecarMailIndexerNone
        let title: String
        let end: KitEnd
        switch screen.indexer {
        case SdkSidecarMailIndexerStanding:
            title = sidecarText("burner_indexer_standing")
            end = .go()
        case SdkSidecarMailIndexerNone:
            title = sidecarText("burner_indexer_not_set_up")
            end = screen.indexerAsk == SdkSidecarBurnerAskSetUp ? .go(sidecarText("burner_indexer_set_up")) : .go()
        case SdkSidecarMailIndexerLoading:
            title = sidecarText("burner_indexer")
            end = .busy
        default:
            title = sidecarText("burner_indexer_unknown")
            end = .go()
        }
        return KitRow(
            title: title,
            supporting: isNone && screen.indexerAsk == SdkSidecarBurnerAskAdmin ? sidecarText("burner_indexer_ask") : nil,
            end: end,
            isSelected: open.selected == .indexer,
            action: { open(.indexer) }
        )
    }

    // MARK: the lists

    @ViewBuilder
    private func inboxes(_ screen: BurnerHomeScreen) -> some View {
        // before the first address the field above is where one is made
        if !screen.inboxes.rows.isEmpty || !screen.inboxesErrorId.isEmpty {
            KitSection(
                title: sidecarText("burner_inboxes"),
                action: screen.canAddInbox
                    ? KitAction(label: sidecarText("burner_add_inbox")) { controller?.openNewInbox() }
                    : nil
            ) {
                unreadable(screen.inboxesErrorId)
                KitRows(rows: screen.inboxes.rows) { row in
                    let route: BurnerRoute = row.kind == SdkSidecarMailInboxAll
                        ? .allInboxes
                        : .inbox(address: row.address)
                    KitRow(
                        title: BurnerHomeWords.title(row),
                        supporting: BurnerHomeWords.line(row),
                        end: .go(row.unread?.words),
                        isSelected: open.selected == route,
                        action: { open(route) }
                    )
                    .accessibilityValue(Text(verbatim: row.unread?.spoken ?? ""))
                }
            }
        }
    }

    @ViewBuilder
    private func groups(_ screen: BurnerHomeScreen) -> some View {
        let isNone = screen.groupCount == 0 && screen.groupsErrorId.isEmpty
        // before the first address there is nobody to share one with yet
        if !(isNone && screen.create != nil) && !(screen.groups.rows.isEmpty && !screen.query.isEmpty) {
            KitSection(
                title: sidecarText("burner_groups"),
                action: screen.create == nil
                    ? KitAction(label: sidecarText("burner_new_group")) { open(.newGroup) }
                    : nil
            ) {
                unreadable(screen.groupsErrorId)
                if isNone {
                    KitMessage(text: sidecarText("burner_groups_empty"), isInCard: true)
                }
                KitRows(rows: screen.groups.rows) { row in
                    KitRow(
                        title: BurnerHomeWords.title(row),
                        supporting: row.receives ? BurnerHomeWords.people(row) : sidecarText("burner_not_receiving"),
                        end: .go(row.unread?.words),
                        isSelected: open.selected == .group(address: row.address),
                        supportingLines: 1,
                        action: { open(.group(address: row.address)) }
                    )
                    .accessibilityValue(Text(verbatim: row.unread?.spoken ?? ""))
                }
            }
        }
    }

    @ViewBuilder
    private func categories(_ screen: BurnerHomeScreen) -> some View {
        if !(screen.categories.rows.isEmpty && screen.burned.rows.isEmpty && !screen.query.isEmpty) {
            KitSection(
                title: sidecarText("burner_categories"),
                action: KitAction(label: sidecarText("burner_new_category")) { open(.newCategory) }
            ) {
                unreadable(screen.categoriesErrorId)
                if !screen.loginsErrorId.isEmpty {
                    loginsUnread(screen.loginsErrorId)
                        .padding(.bottom, KitSpace.gap(.tight))
                }
                if screen.categoryCount == 0, screen.categoriesErrorId.isEmpty {
                    KitMessage(text: sidecarText("burner_categories_empty"), isInCard: true)
                }
                categoryRows(screen.categories.rows, codes: screen.codes)
                BurnerMore(edges: screen.categories.edges, count: screen.categories.rows.count) {
                    controller?.loadMoreCategories()
                }
            }
            if 0 < screen.burnedCount {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("burner_burned", screen.burnedCount),
                            end: .act(KitAction(
                                label: screen.isBurnedOpen ? String(localized: "Hide") : sidecarText("burner_category_show")
                            ) {
                                controller?.setBurnedOpen(!screen.isBurnedOpen)
                            })
                        )
                    }
                    if screen.isBurnedOpen {
                        categoryRows(screen.burned.rows, codes: [])
                            .padding(.top, KitSpace.gap(.tight))
                        BurnerMore(edges: screen.burned.edges, count: screen.burned.rows.count) {
                            controller?.loadMoreBurned()
                        }
                    }
                }
            }
        }
    }

    /// A category, or a live code right under its own.
    private enum CategoryItem: Identifiable {
        case category(BurnerHomeScreen.Category)
        /// its place among its category's codes, since an id is no place for a
        /// code
        case code(BurnerHomeScreen.Code, index: Int)

        var id: String {
            switch self {
            case .category(let row):
                return "category:" + row.id
            case .code(let code, let index):
                return "code:\(index):" + code.category
            }
        }
    }

    private func categoryRows(_ rows: [BurnerHomeScreen.Category], codes: [BurnerHomeScreen.Code]) -> some View {
        let live = Dictionary(grouping: codes, by: \.category)
        let items = rows.flatMap { row -> [CategoryItem] in
            [.category(row)] + (live[row.id] ?? []).enumerated().map { .code($1, index: $0) }
        }
        return KitRows(rows: items) { item in
            switch item {
            case .category(let row):
                KitRow(
                    title: BurnerHomeWords.title(row),
                    supporting: BurnerHomeWords.line(row),
                    end: .go(row.unread.flatMap { $0.isAny ? $0.words : nil }),
                    isSelected: open.selected == .category(label: row.id),
                    action: { open(.category(label: row.id)) }
                )
                .accessibilityValue(Text(verbatim: row.unread?.spoken ?? ""))
            case .code(let code, _):
                KitRow(
                    title: burnerAddress(code.text),
                    end: .act(KitAction(label: sidecarText("burner_copy_code")) {
                        KitCopy.copy(code.code, isSecret: true)
                    })
                )
                .privacySensitive()
            }
        }
    }

    // a list that couldn't be read says so in its own place, and the others stay
    @ViewBuilder
    private func unreadable(_ errorId: String) -> some View {
        if !errorId.isEmpty {
            KitMessage(
                text: String(localized: "Couldn't load. Check your connection and try again."),
                action: KitAction(label: String(localized: "Retry")) { controller?.retry() },
                isInCard: true
            )
            .padding(.bottom, KitSpace.gap(.tight))
        }
    }
}

/// In the place of Create your address, and of turning mail on: why nobody in
/// this network has one yet, and who changes that.
private struct BurnerNetworkRulesCard: View {
    let rules: BurnerNetworkRules
    let onTurnOn: () -> Void

    var body: some View {
        KitGroup {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                BurnerLine(text: BurnerHomeWords.rules(rules))
                if rules.stateId == SdkSidecarMailRulesTurnOn {
                    if rules.isPausingDevices {
                        BurnerLine(text: sidecarText("burner_rules_older_devices"))
                    }
                    if let error = BurnerHomeWords.rulesError(rules.errorId) {
                        BurnerLine(text: error, tone: .caution)
                    }
                    KitButton(
                        action: KitAction(
                            label: sidecarText("burner_rules_turn_on_button"), isEnabled: rules.canTurnOn, run: onTurnOn
                        ),
                        weight: .primary,
                        isFullWidth: true,
                        isBusy: rules.isTurningOn
                    )
                }
            }
            .padding(KitSpace.edge)
        }
    }
}

/// B2: the person's first address.
private struct BurnerCreateAddress: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let form: BurnerAddressForm
    let sendWhenApproved: Bool?
    let controller: BurnerHomeController?

    var body: some View {
        let actions = BurnerAddressActions(
            edit: { controller?.editName($0) },
            checkAgain: { controller?.checkNameAgain() },
            create: { controller?.createAddress() }
        )
        KitGroup {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                Text(verbatim: sidecarText("burner_create_title"))
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .accessibilityAddTraits(.isHeader)
                BurnerLine(text: sidecarText("burner_create_line"))
                BurnerAddressField(form: form, actions: actions)
                KitButton(
                    action: form.create(sidecarText("burner_create_button"), actions),
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: form.isCreating
                )
            }
            .padding(KitSpace.edge)
            if let sendWhenApproved {
                BurnerSendWhenApprovedRow(isOn: sendWhenApproved) { controller?.setSendWhenApproved($0) }
            }
        }
    }
}

/// B9: another address, what it is called, and whether All inboxes takes its
/// mail.
private struct BurnerNewInboxSheet: View {
    let inbox: BurnerNewInbox
    let sendWhenApproved: Bool?
    let controller: BurnerHomeController?

    @State private var name = ""

    private var isMade: Bool { inbox.settings != SdkSidecarNewInboxSettingsNone }

    var body: some View {
        let actions = BurnerAddressActions(
            edit: { controller?.editNewInbox($0) },
            checkAgain: { controller?.checkNewInboxAgain() },
            create: { controller?.createInbox() }
        )
        KitSheet(heading: sidecarText("burner_new_inbox")) {
            if !isMade {
                KitSection {
                    BurnerAddressField(form: inbox.form, actions: actions)
                }
            }
            KitSection {
                BurnerField(
                    label: sidecarText("burner_inbox_name"),
                    text: $name,
                    isEnabled: !inbox.form.isCreating
                )
                .onAppear { name = inbox.displayName }
                .onChange(of: name) { name in
                    controller?.setNewInboxSettings(displayName: name, isInAllInboxes: inbox.isInAllInboxes)
                }
            }
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("burner_inbox_in_all"),
                        end: .toggle(isOn: inbox.isInAllInboxes) { isOn in
                            controller?.setNewInboxSettings(displayName: name, isInAllInboxes: isOn)
                        },
                        isEnabled: !inbox.form.isCreating
                    )
                    if !isMade, let sendWhenApproved {
                        BurnerSendWhenApprovedRow(isOn: sendWhenApproved) { controller?.setSendWhenApproved($0) }
                    }
                }
            }
            if inbox.settings == SdkSidecarNewInboxSettingsFailed {
                KitSection {
                    KitMessage(text: sidecarText("burner_inbox_settings_failed"), isInCard: true)
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeNewInbox() },
                // once the inbox stands, only its settings are sent again
                primary: isMade
                    ? KitAction(label: String(localized: "Retry")) { controller?.saveNewInboxSettings() }
                    : inbox.form.create(sidecarText("burner_create_inbox"), actions),
                isBusy: inbox.form.isCreating || inbox.settings == SdkSidecarNewInboxSettingsSaving
            )
        }
    }
}

/// The mail is on another device that this one can't read yet: its name, and
/// the two ways on. Never Create your address, since the person may have one.
struct BurnerElsewhere: View {
    let receiver: BurnerReceiver?
    let onPair: () -> Void
    let onStore: () -> Void

    var body: some View {
        KitAttention(
            title: sidecarText(
                "burner_provider_elsewhere",
                receiver?.words ?? sidecarText("burner_provider_other_device")
            ),
            message: sidecarText("burner_provider_pair_or_store"),
            actions: [
                receiver?.canPair == true
                    ? KitAction(label: sidecarText("burner_provider_pair"), run: onPair) : nil,
                receiver?.canStoreIndexer == true
                    ? KitAction(label: sidecarText("burner_provider_store"), run: onStore) : nil,
            ].compactMap { $0 }
        )
    }
}

/// Whose device the mail shown is on: "Live from sam-laptop", or that it is
/// away and since when.
struct BurnerReceiverLine: View {
    let receiver: BurnerReceiver

    var body: some View {
        KitNote(text: receiver.isOnline
            ? sidecarText("burner_live_from", receiver.words)
            : KitRules.facts([
                sidecarText("burner_search_device_offline", receiver.words),
                receiver.offlineSince.map(burnerUpdated),
            ]) ?? "")
    }
}

enum BurnerHomeWords {
    static func rules(_ rules: BurnerNetworkRules) -> String {
        switch rules.stateId {
        case SdkSidecarMailRulesTurnOn: return sidecarText("burner_rules_turn_on")
        case SdkSidecarMailRulesAskAdmin: return sidecarText("burner_rules_ask_admin")
        case SdkSidecarMailRulesWait: return sidecarText("burner_rules_wait")
        case SdkSidecarMailRulesPolicy: return sidecarText("burner_rules_policy")
        // one this build doesn't know
        default: return sidecarText("burner_unavailable")
        }
    }

    static func rulesError(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarMailRulesErrorNone: return nil
        case SdkSidecarMailRulesErrorOffline: return sidecarText("compute_pay_offline")
        default: return sidecarText("burner_rules_failed")
        }
    }

    static func title(_ row: BurnerHomeScreen.Inbox) -> String {
        if row.kind == SdkSidecarMailInboxAll {
            return sidecarText("burner_all_inboxes")
        }
        return hasName(row) ? row.name : burnerAddress(row.address)
    }

    private static func hasName(_ row: BurnerHomeScreen.Inbox) -> Bool {
        !row.name.isEmpty && row.name != row.address
    }

    static func line(_ row: BurnerHomeScreen.Inbox) -> String? {
        let kind: String?
        switch row.kind {
        case _ where !row.receives:
            kind = sidecarText("burner_not_receiving")
        case SdkSidecarMailInboxMain:
            kind = sidecarText("burner_inbox_main")
        case SdkSidecarMailInboxAgent:
            kind = sidecarText("burner_inbox_agent")
        case SdkSidecarMailInboxAdmin:
            kind = sidecarText("burner_inbox_admin", burnerAddress("postmaster@"), burnerAddress("abuse@"))
        default:
            kind = nil
        }
        return KitRules.facts([hasName(row) ? burnerAddress(row.address) : nil, kind])
    }

    /// A group's people: "you, dana, 2 others".
    static func people(_ row: BurnerHomeScreen.Inbox) -> String {
        let named = (row.isMember ? [sidecarText("burner_group_you")] : []) + row.people
        if named.isEmpty {
            return row.otherCount == 0
                ? sidecarText("burner_group_nobody")
                : sidecarText("burner_group_people", row.otherCount)
        }
        let others = row.otherCount == 0 ? [] : [sidecarText("burner_group_others", row.otherCount)]
        return (named + others).formatted(.list(type: .and, width: .narrow))
    }

    private static func sites(_ row: BurnerHomeScreen.Category) -> String {
        row.sites.joined(separator: ", ") + (0 < row.moreSiteCount ? ", +" + row.moreSiteCount.formatted() : "")
    }

    static func title(_ row: BurnerHomeScreen.Category) -> String {
        row.sites.isEmpty ? burnerAddress(row.id) : sites(row)
    }

    static func line(_ row: BurnerHomeScreen.Category) -> String? {
        KitRules.facts([
            row.isPaused ? sidecarText("burner_paused") : nil,
            row.address != row.id || !row.sites.isEmpty ? burnerAddress(row.address) : nil,
            holds(password: row.hasPassword, passkey: row.hasPasskey, code: row.hasCode, notes: row.hasNotes),
        ])
    }

    static func line(_ login: CategoryScreen.Login) -> String? {
        KitRules.facts([
            login.account,
            login.state == SdkSidecarMailLoginArchived ? sidecarText("burner_category_burned") : nil,
            holds(password: login.hasPassword, passkey: login.hasPasskey, code: login.hasCode, notes: login.hasNotes),
        ])
    }

    /// What a login or a category's logins hold, never a value: "Password,
    /// Code, Notes".
    private static func holds(password: Bool, passkey: Bool, code: Bool, notes: Bool) -> String? {
        let parts = [
            password ? String(localized: "Password") : nil,
            passkey ? sidecarText("burner_category_passkey") : nil,
            code ? sidecarText("burner_code") : nil,
            notes ? sidecarText("burner_notes") : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
