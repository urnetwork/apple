//
//  CategoryController.swift
//  URnetwork
//
//  A category as plain values: its addresses, its logins with which secrets
//  each holds, and its latest mail (DESIGN-UI B6, B7, B8, B13; sdk,
//  sidecar_mail_category_view_controller.go). No secret is in them: the
//  controller answers one on its own, as it is drawn.
//

import Foundation
import URnetworkSdk

struct CategoryScreen: SidecarScreenValue {
    struct Address: Identifiable {
        let id: String
        let isCurrent: Bool
        let receives: Bool
        let endsAt: Date?
    }

    /// A login of one site. Of its secrets it says only which there are.
    struct Login: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let username: String
        let address: String
        /// an SdkSidecarMailLogin* value
        let state: String
        let hasPassword: Bool
        let hasNotes: Bool
        let hasCode: Bool
        let hasPasskey: Bool
        let canRotate: Bool
        /// the person can be done with it, in one act
        let canEnd: Bool
        /// what opens it on a page of its own, "" in a category's list
        let pageKey: String

        /// By its site, else by who signs in with it, else by its address.
        var title: String {
            if !name.isEmpty {
                return name
            }
            return username.isEmpty ? burnerAddress(address) : username
        }

        /// Who signs in, where the title doesn't say it.
        var account: String? {
            name.isEmpty || username.isEmpty ? nil : username
        }
    }

    /// The logins that changed on one day.
    struct LoginDay: Identifiable {
        /// an SdkSidecarDay* value, a month as "2026-11",
        /// SdkSidecarMailLoginArchived, or "" where it isn't known
        let id: String
        let logins: [Login]
    }

    /// The device is to be unlocked once, for one look at one secret or for
    /// the whole of "Done with this login", and `number` answered (UI-90).
    struct Unlock: Equatable {
        let number: Int64
        /// the login's site
        let name: String
        /// an SdkSidecarMailSecret* value
        let secret: String
    }

    /// What shows of one secret. Its text is asked for by `number`.
    struct Reveal: Equatable {
        let number: Int64
        let loginId: String
        /// an SdkSidecarMailSecret* value
        let secret: String
        let shown: KitShown
    }

    struct Form: Equatable {
        /// "" for a new one
        let loginId: String
        let address: String
        let name: String
        let username: String
        let hasPassword: Bool
        /// nil until the notes are asked for
        let notes: KitShown?
        let canSave: Bool
        let task: BurnerTask
    }

    struct AddressRotation: Equatable {
        let canRotate: Bool
        let isModeLocked: Bool
        let isStopNow: Bool
        let task: BurnerTask
        // done: the one before, the one now, and when the one before ends, nil
        // for at once
        let previousAddress: String
        let address: String
        let endsAt: Date?
    }

    struct PasswordRotation: Equatable {
        let loginId: String
        let name: String
        let drawn: KitShown
        /// the sdk still holds the one drawn: it shows until its answer is
        /// known, or the screen went
        let hasPassword: Bool
        /// rises with each password drawn
        let drawNumber: Int64
        let length: Int
        let hasCapitals: Bool
        let hasDigits: Bool
        let hasSymbols: Bool
        let canDraw: Bool
        let canRotate: Bool
        let task: BurnerTask
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var label = ""
    var name = ""
    /// an SdkSidecarMailCategory* value
    var state = ""
    var addresses: [Address] = []
    var canManage = false
    var task = BurnerTask()
    var vaultErrorId = ""
    var logins = SidecarRows<Login>()
    /// the same under when they last changed, none for a few
    var loginDays: [LoginDay] = []
    var loginCount = 0
    var canSearchLogins = false
    var canAddLogin = false
    var canEditLogins = false
    var unlock: Unlock?
    var reveal: Reveal?
    var form: Form?
    var addressRotation: AddressRotation?
    var passwordRotation: PasswordRotation?
    /// where one login's address got mail from, nil while not asked for
    var uses: KitShown?
    var usedLoginId = ""
    var usedDomains: [String] = []
    /// "Done with this login", nil while not open
    var end: LoginEnd?
    /// the logins deleted in the last days, the last one first
    var trash: [TrashedLogin] = []
    var trashTask = BurnerTask()
    var mail = SidecarRows<MailRow>()
    var mailShown = KitShown.loading
    var mailUnread: BurnerCount?
}

final class CategoryController: SidecarScreenController {
    private let category: SdkSidecarMailCategoryViewController

    init?(_ source: SidecarSource, label: String) {
        guard let category = source.sidecar.openMailCategoryViewController(source.api) else { return nil }
        self.category = category
        category.showCategory(label)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = category.add(Changed(changed))
        return { sub?.close() }
    }

    func start() {
        // where the person is now: the days are theirs
        let zone = BurnerZone()
        category.setTimeZone(zone.name, offsetSeconds: zone.offsetSeconds)
        category.start()
    }

    func stop() { category.stop() }
    func close() { category.close() }

    func read(after held: CategoryScreen?) -> CategoryScreen? {
        guard let snapshot = category.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? CategoryScreen(), snapshot) { return next }
        return category.getSnapshotSince(0).flatMap { Self.next(CategoryScreen(), $0) }
    }

    private static func next(_ held: CategoryScreen, _ snapshot: SdkSidecarMailCategorySnapshot) -> CategoryScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.label = snapshot.label
        next.name = snapshot.name
        next.state = snapshot.state
        next.addresses = burnerValues(snapshot.addresses?.len()) { index in
            snapshot.addresses?.get(index).map {
                .init(
                    id: $0.address,
                    isCurrent: $0.current,
                    receives: $0.receives,
                    endsAt: sidecarDate(millis: $0.endsMillis)
                )
            }
        }
        next.canManage = snapshot.canManage
        next.task = BurnerTask(snapshot.task)
        next.vaultErrorId = snapshot.vaultErrorId
        next.loginCount = snapshot.loginCount
        next.canSearchLogins = snapshot.canSearchLogins
        next.canAddLogin = snapshot.canAddLogin
        next.canEditLogins = snapshot.canEditLogins
        next.unlock = snapshot.unlock.map { .init(number: $0.number, name: $0.name, secret: $0.secret) }
        next.reveal = snapshot.reveal.map {
            .init(number: $0.number, loginId: $0.entryId, secret: $0.secret, shown: KitShown($0.read))
        }
        next.form = snapshot.form.map {
            .init(
                loginId: $0.entryId,
                address: $0.address,
                name: $0.name,
                username: $0.username,
                hasPassword: $0.hasPassword,
                notes: $0.notes.map { KitShown($0) },
                canSave: $0.canSave,
                task: BurnerTask($0.task)
            )
        }
        next.addressRotation = snapshot.addressRotation.map {
            .init(
                canRotate: $0.canRotate,
                isModeLocked: $0.modeLocked,
                isStopNow: $0.stopNow,
                task: BurnerTask($0.task),
                previousAddress: $0.previousAddress,
                address: $0.address,
                endsAt: sidecarDate(millis: $0.endsMillis)
            )
        }
        next.passwordRotation = snapshot.passwordRotation.map(rotation)
        next.uses = snapshot.usedRead.map { KitShown($0) }
        next.usedLoginId = snapshot.usedEntryId
        next.usedDomains = burnerValues(snapshot.used?.len()) { snapshot.used?.get($0)?.domain }
        next.end = snapshot.end.map(LoginEnd.init)
        next.trash = burnerValues(snapshot.trash?.len()) { snapshot.trash?.get($0).map(TrashedLogin.init) }
        next.trashTask = BurnerTask(snapshot.trashTask)
        next.mailShown = KitShown(snapshot.mailRead)
        next.mailUnread = snapshot.mailUnread.map(BurnerCount.init)
        let fits = next.logins.apply(snapshot.loginList) { snapshot.logins?.get($0).map(login) }
            && next.mail.apply(snapshot.mailList) { snapshot.mail?.get($0).map(MailRow.init) }
        next.loginDays = days(snapshot.loginDays, of: next.logins.rows)
        return fits ? next : nil
    }

    // each day counts the logins under it, from the first
    private static func days(
        _ days: SdkSidecarMailDayList?,
        of logins: [CategoryScreen.Login]
    ) -> [CategoryScreen.LoginDay] {
        var index = 0
        var headed: [CategoryScreen.LoginDay] = []
        for day in burnerValues(days?.len(), { days?.get($0) }) {
            let count = max(0, day.count)
            headed.append(.init(id: day.day, logins: Array(logins.dropFirst(index).prefix(count))))
            index += count
        }
        // a list and its days are of one snapshot, and are drawn whole if they
        // ever were not
        return index == logins.count ? headed : []
    }

    static func login(_ login: SdkSidecarMailLogin) -> CategoryScreen.Login {
        .init(
            id: login.key,
            version: login.version,
            name: login.name,
            username: login.username,
            address: login.address,
            state: login.group,
            hasPassword: login.hasPassword,
            hasNotes: login.hasNotes,
            hasCode: login.hasCode,
            hasPasskey: login.hasPasskey,
            canRotate: login.canRotate,
            canEnd: login.canEnd,
            pageKey: login.pageKey
        )
    }

    private static func rotation(_ rotation: SdkSidecarMailPasswordRotation) -> CategoryScreen.PasswordRotation {
        .init(
            loginId: rotation.entryId,
            name: rotation.name,
            drawn: KitShown(rotation.drawn),
            hasPassword: rotation.hasPassword,
            drawNumber: rotation.drawNumber,
            length: rotation.length,
            hasCapitals: rotation.capital,
            hasDigits: rotation.digits,
            hasSymbols: rotation.symbols,
            canDraw: rotation.canDraw,
            canRotate: rotation.canRotate,
            task: BurnerTask(rotation.task)
        )
    }

    // MARK: the secrets, each read as it is drawn and kept nowhere

    /// The text that shows, "" for one that ended.
    func revealedText(_ reveal: CategoryScreen.Reveal) -> String { category.revealedText(reveal.number) }
    /// The password drawn for a rotation.
    func newPassword() -> String { category.newPassword() }
    /// What a login's notes begin with, once they were asked for.
    func loginNotes() -> String { category.loginNotes() }

    // MARK: what the person does. Each returns at once

    func retry() { category.refresh() }
    func setPaused(_ isPaused: Bool) { category.setPaused(isPaused) }
    func burn(_ label: String) { category.burn(label) }
    func searchLogins(_ query: String) { category.searchLogins(query) }
    func loadMoreLogins() { category.loadMoreLogins() }
    /// `secret` is an SdkSidecarMailSecret* value.
    func reveal(_ secret: String, of loginId: String) { category.reveal(loginId, secret: secret) }
    func hideReveal() { category.hideReveal() }
    /// What came of the system's prompt for the unlock with this number.
    func unlocked(_ number: Int64, _ isUnlocked: Bool) { category.unlocked(number, ok: isUnlocked) }
    func showUses(of loginId: String) { category.showUses(loginId) }
    func hideUses() { category.hideUses() }

    /// "" for a new one.
    func openForm(_ loginId: String) { category.openLoginForm(loginId) }
    func closeForm() { category.closeLoginForm() }
    func editName(_ text: String) { category.editLoginName(text) }
    func editUsername(_ text: String) { category.editLoginUsername(text) }
    func editPassword(_ text: String) { category.editLoginPassword(text) }
    func editNotes(_ text: String) { category.editLoginNotes(text) }
    func showNotes() { category.showLoginNotes() }
    func saveLogin() { category.saveLogin() }
    /// The person changed the address at the login's site.
    func moveLogin(_ loginId: String) { category.moveLogin(loginId) }

    /// Reads what being done with a login does, before the person says so.
    func reviewEnd(_ loginId: String) { category.reviewEnd(loginId) }
    /// Does all of it, or what is left. For an older review it only reads anew.
    func endLogin(_ end: LoginEnd) { category.endLogin(end.loginId, version: end.version) }
    /// One that runs goes on.
    func closeEnd() { category.closeEnd() }
    func putBack(_ loginId: String) { category.putBack(loginId) }

    func openAddressRotation() { category.openAddressRotation() }
    func closeAddressRotation() { category.closeAddressRotation() }
    func setStopNow(_ isStopNow: Bool) { category.setStopNow(isStopNow) }
    func rotateAddress(of label: String) { category.rotateAddress(label) }

    func openPasswordRotation(_ loginId: String) { category.openPasswordRotation(loginId) }
    func closePasswordRotation() { category.closePasswordRotation() }
    func redrawPassword() { category.redrawPassword() }
    func setPasswordRules(length: Int, hasCapitals: Bool, hasDigits: Bool, hasSymbols: Bool) {
        category.setPasswordRules(length, capital: hasCapitals, digits: hasDigits, symbols: hasSymbols)
    }
    /// `note` stands over the old password in the login's notes.
    func rotatePassword(note: String) { category.rotatePassword(note) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailCategoryListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailCategoryChanged() { changed() }
}
