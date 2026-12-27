//
//  CategoryView.swift
//  URnetwork
//
//  A category (DESIGN-UI B6): its address, the login of each site with what
//  there is of it, one secret shown at a time, and its latest mail.
//

import SwiftUI
import URnetworkSdk

struct CategoryView: View {
    let label: String
    /// the form of a new login opens over it (B8)
    let isAddingSite: Bool
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { CategoryController($0, label: label) }) { screen, controller in
            CategoryPage(screen: screen, controller: controller, open: open, isAddingSite: isAddingSite)
        }
    }
}

private struct CategoryPage: View {
    let screen: CategoryScreen?
    let controller: CategoryController?
    let open: SidecarOpen<BurnerRoute>
    let isAddingSite: Bool

    @State private var confirmation: KitConfirmation?
    @State private var query = ""
    @State private var hasOpenedForm = false
    /// the login that was put back last
    @State private var returnedId = ""

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: title, menu: menu) {
            if let said {
                KitNote(text: said)
                    .padding(.top, KitSpace.gap(.tight))
            }
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: isLogins
                    ? sidecarText("burner_category_login_unavailable") : sidecarText("burner_category_unavailable")),
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    content(screen)
                }
            }
        }
        .kitConfirmation($confirmation)
        .sidecarSearch(query, in: controller) { controller?.searchLogins($0) }
        .modifier(CategorySheets(screen: screen, controller: controller))
        .task(id: screen?.unlock) {
            // the system's own prompt, once for each secret that is asked for
            guard let unlock = screen?.unlock, let controller else { return }
            let isUnlocked = await BittensorDeviceAuthenticator()
                .authenticate(reason: CategoryWords.unlock(unlock))
            controller.unlocked(unlock.number, isUnlocked)
        }
        .kitOnChange(of: screen?.canAddLogin) { canAdd in
            if isAddingSite, !hasOpenedForm, canAdd == true {
                hasOpenedForm = true
                controller?.openForm("")
            }
        }
    }

    /// No category, but saved logins that none holds: one of them, or, with no
    /// name of its own, their list.
    private var isLogins: Bool { screen?.state == SdkSidecarMailCategoryLogins }

    private var title: String {
        if let name = screen?.name, !name.isEmpty {
            return name
        }
        return isLogins ? sidecarText("burner_logins") : sidecarText("burner_category")
    }

    /// What the last Pause, Resume or Burn came to.
    private var said: String? {
        screen?.task.words(unknown: sidecarText("burner_category_write_unknown"), refused: burnerRefusal)
    }

    private var menu: [KitAction] {
        guard let screen, shown.body == .content, screen.canManage,
              screen.state != SdkSidecarMailCategoryBurned else { return [] }
        let isPaused = screen.state == SdkSidecarMailCategoryPaused
        let burn = KitAction(label: sidecarText("burner_category_burn"), isDanger: true) {
            controller?.burn(screen.label)
        }
        return [
            KitAction(label: sidecarText("burner_category_rotate_address")) { controller?.openAddressRotation() },
            KitAction(
                label: isPaused ? sidecarText("burner_category_resume") : sidecarText("burner_category_pause")
            ) {
                controller?.setPaused(!isPaused)
            },
            KitAction(label: burn.label, isDanger: true) {
                confirmation = KitConfirmation(
                    title: burn.label,
                    message: sidecarText("burner_category_burn_line") + "\n" + sidecarText("burner_address_bounces"),
                    action: burn
                )
            },
        ]
    }

    @ViewBuilder
    private func content(_ screen: CategoryScreen) -> some View {
        if !isLogins {
            addresses(screen)
        }
        let isOne = isLogins && !screen.name.isEmpty
        KitSection(
            title: isOne ? nil : sidecarText("burner_sites", screen.loginCount),
            action: screen.canAddLogin && !isOne
                ? KitAction(label: sidecarText("burner_category_add_site")) { controller?.openForm("") }
                : nil
        ) {
            logins(screen)
        }
        if screen.vaultErrorId.isEmpty {
            ForEach(screen.loginDays) { day in
                KitSection(title: day.id.isEmpty ? nil : CategoryWords.day(day.id)) {
                    cards(day.logins, screen)
                }
            }
            BurnerMore(edges: screen.logins.edges, count: screen.logins.rows.count) {
                controller?.loadMoreLogins()
            }
            if let returned = returned(screen) {
                KitNote(text: returned)
                    .padding(.top, KitSpace.gap(.tight))
            }
            LoginTrash(logins: screen.trash, task: screen.trashTask) { login in
                returnedId = login.id
                controller?.putBack(login.id)
            }
        }
        if !isLogins {
            KitSection(title: sidecarText("burner_folder_inbox")) {
                mail(screen)
            }
        }
    }

    /// What the last Put back came to, where the list doesn't say it: it wasn't
    /// done, or the login is back among the archived ones and gets no mail.
    private func returned(_ screen: CategoryScreen) -> String? {
        let said = screen.trashTask.words(
            unknown: sidecarText("burner_category_write_unknown"), refused: burnerRefusal
        )
        if let said {
            return said
        }
        return screen.logins.rows.contains { $0.id == returnedId && $0.state == SdkSidecarMailLoginArchived }
            ? sidecarText("burner_login_back_burned") : nil
    }

    private func addresses(_ screen: CategoryScreen) -> some View {
        KitSection {
            KitRows(rows: screen.addresses) { address in
                KitRow(
                    title: burnerAddress(address.id),
                    supporting: CategoryWords.address(address, state: screen.state),
                    end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(address.id) })
                )
            }
            if screen.state == SdkSidecarMailCategoryPaused {
                KitNote(text: sidecarText("burner_category_pause_line"))
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
    }

    /// The login of each site, many of them under when they last changed.
    @ViewBuilder
    private func logins(_ screen: CategoryScreen) -> some View {
        if !screen.vaultErrorId.isEmpty {
            KitMessage(
                text: BurnerSecretWords.vault(screen.vaultErrorId),
                action: KitAction(label: String(localized: "Retry")) { controller?.retry() },
                isInCard: true
            )
        } else {
            if screen.canSearchLogins {
                KitSearch(text: $query, label: sidecarText("burner_search_title"))
                    .padding(.bottom, KitSpace.gap(.tight))
            }
            if screen.loginDays.isEmpty {
                cards(screen.logins.rows, screen)
            }
        }
    }

    private func cards(_ logins: [CategoryScreen.Login], _ screen: CategoryScreen) -> some View {
        KitRows(rows: logins) { login in
            CategoryLoginCard(login: login, screen: screen, controller: controller, open: open)
        }
    }

    /// The latest of its inbox, and the way to all of it.
    @ViewBuilder
    private func mail(_ screen: CategoryScreen) -> some View {
        KitRows(rows: screen.mail.rows) { row in
            MailRowView(
                row: row,
                day: "",
                isSelected: false,
                onOpen: { open(.message(id: row.id)) }
            )
        }
        KitGroup {
            KitRow(
                title: sidecarText("burner_category_open_inbox"),
                supporting: CategoryWords.mail(screen.mailShown.body),
                end: .go(screen.mailUnread.flatMap { $0.isAny ? $0.words : nil }),
                action: { open(.categoryInbox(label: screen.label)) }
            )
        }
        .padding(.top, screen.mail.rows.isEmpty ? 0 : KitSpace.gap(.tight))
    }
}

/// One login: its secrets, one shown at a time, and what can be changed of it.
private struct CategoryLoginCard: View {
    let login: CategoryScreen.Login
    let screen: CategoryScreen
    let controller: CategoryController?
    let open: SidecarOpen<BurnerRoute>

    private var isArchived: Bool { login.state == SdkSidecarMailLoginArchived }

    /// A Mac's web browsers ask Burner for it, which its page explains. On an
    /// iPhone and an iPad the system does that in every app.
    private var hasPasskeyRow: Bool {
        #if os(macOS)
        login.hasPasskey && !isArchived
        #else
        false
        #endif
    }

    private var reveal: CategoryScreen.Reveal? {
        screen.reveal.flatMap { $0.loginId == login.id ? $0 : nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            KitRow(
                title: login.title,
                supporting: KitRules.facts([
                    login.account,
                    login.hasPasskey && !hasPasskeyRow ? sidecarText("burner_category_passkey") : nil,
                    isArchived ? sidecarText("burner_category_burned") : nil,
                ]),
                end: .menu(menu, label: sidecarText("burner_more"))
            )
            if login.state == SdkSidecarMailLoginEarlier {
                KitRow(
                    title: sidecarText("burner_rotate_update_site"),
                    supporting: burnerAddress(login.address),
                    end: .act(KitAction(label: String(localized: "Done")) { controller?.moveLogin(login.id) })
                )
            }
            if login.hasPassword {
                secret(SdkSidecarMailSecretPassword)
            }
            if login.hasCode, !isArchived {
                secret(SdkSidecarMailSecretCode)
            }
            #if os(macOS)
            if hasPasskeyRow {
                KitRow(title: sidecarText("burner_category_passkey"), end: .go()) { open(.passkey(loginId: login.id)) }
            }
            #endif
            if reveal?.secret == SdkSidecarMailSecretNotes {
                secret(SdkSidecarMailSecretNotes)
            }
            if login.canEnd {
                KitRow(title: sidecarText("burner_login_done"), end: .go()) { controller?.reviewEnd(login.id) }
            }
        }
    }

    private var menu: [KitAction] {
        [
            login.hasNotes
                ? KitAction(label: sidecarText("burner_notes")) { toggle(SdkSidecarMailSecretNotes) } : nil,
            screen.canEditLogins
                ? KitAction(label: sidecarText("burner_category_edit_login")) { controller?.openForm(login.id) } : nil,
            screen.canEditLogins && login.canRotate
                ? KitAction(label: sidecarText("burner_category_rotate_password")) {
                    controller?.openPasswordRotation(login.id)
                } : nil,
            // without an address no mail came for it
            login.address.isEmpty
                ? nil : KitAction(label: sidecarText("burner_login_mail_from")) { controller?.showUses(of: login.id) },
        ].compactMap { $0 }
    }

    private func toggle(_ secret: String) {
        // one that shows or is on its way is hidden, and one that failed is read
        // again
        if let reveal, reveal.secret == secret, [.content, .skeleton].contains(reveal.shown.body) {
            controller?.hideReveal()
        } else {
            controller?.reveal(secret, of: login.id)
        }
    }

    /// One of its secrets, shown or not. The text is asked for as it is drawn.
    @ViewBuilder
    private func secret(_ secret: String) -> some View {
        let label = CategoryWords.secret(secret)
        let reveal = self.reveal.flatMap { $0.secret == secret ? $0 : nil }
        let show = KitAction(
            label: reveal == nil ? sidecarText("burner_category_show") : String(localized: "Hide")
        ) {
            toggle(secret)
        }
        switch reveal?.shown.body {
        case nil:
            KitRow(title: label, end: .act(show))
        case .skeleton:
            KitRow(title: label, end: .busy)
        case .content:
            KitRow(title: label, end: .act(show))
            if let reveal, let controller {
                BurnerSecretText(
                    text: controller.revealedText(reveal),
                    isCode: secret != SdkSidecarMailSecretNotes
                )
                .padding(.bottom, KitSpace.s)
            }
        case .empty:
            KitRow(title: label, supporting: sidecarText("burner_category_secret_unavailable"))
        case .failed:
            KitRow(
                title: label,
                supporting: String(localized: "Couldn't load. Check your connection and try again."),
                end: .act(KitAction(label: String(localized: "Retry")) {
                    controller?.reveal(secret, of: login.id)
                })
            )
        case .locked, .unavailable, .notAllowed:
            KitRow(title: label, supporting: BurnerSecretWords.unavailable)
        }
    }
}

enum CategoryWords {
    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Which secret of which site the system's prompt is for, or that it is for
    /// the whole of "Done with this login", which shows nothing.
    static func unlock(_ unlock: CategoryScreen.Unlock) -> String {
        if unlock.secret == SdkSidecarMailSecretEnd {
            return sidecarText("burner_end_unlock", sidecarName(unlock.name))
        }
        return KitRules.facts([unlock.name, secret(unlock.secret)]) ?? ""
    }

    static func secret(_ secret: String) -> String {
        switch secret {
        case SdkSidecarMailSecretPassword:
            return String(localized: "Password")
        case SdkSidecarMailSecretCode:
            return sidecarText("burner_code")
        default:
            return sidecarText("burner_notes")
        }
    }

    /// What logins stand under.
    static func day(_ day: String) -> String {
        day == SdkSidecarMailLoginArchived ? sidecarText("burner_category_burned") : BurnerDay.title(day)
    }

    /// What an address of a category's receives, nil for the one now while it
    /// does.
    static func address(_ address: CategoryScreen.Address, state: String) -> String? {
        if address.isCurrent, state == SdkSidecarMailCategoryPaused {
            return sidecarText("burner_paused")
        }
        if address.isCurrent, state != SdkSidecarMailCategoryBurned {
            return nil
        }
        if !address.receives {
            return sidecarText("burner_category_burned")
        }
        return address.endsAt.map { sidecarText("burner_address_receives_until", date($0)) }
    }

    static func mail(_ body: KitBody) -> String? {
        switch body {
        case .empty:
            return sidecarText("burner_no_mail")
        case .failed, .unavailable:
            return String(localized: "Couldn't load. Check your connection and try again.")
        default:
            return nil
        }
    }

    /// Why a login wasn't changed, by the sdk's id.
    static func loginRefusal(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarMailErrorLogin:
            return sidecarText("burner_category_login_unavailable")
        case SdkSidecarMailErrorNotConsented:
            return sidecarText("burner_logins_not_consented")
        default:
            return burnerRefusal(errorId)
        }
    }
}
