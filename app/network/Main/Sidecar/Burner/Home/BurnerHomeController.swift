//
//  BurnerHomeController.swift
//  URnetwork
//
//  Burner's home as plain values: the person's inboxes, groups and categories,
//  what they start with before they have an address, and New inbox (DESIGN-UI
//  B1, B2, B9; sdk, sidecar_burner_home_view_controller.go).
//

import Foundation
import URnetworkSdk

struct BurnerHomeScreen: SidecarScreenValue {
    /// All inboxes, one of the person's, or a group.
    struct Inbox: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarMailInbox* value
        let kind: String
        let address: String
        let name: String
        /// nil where it isn't known
        let unread: BurnerCount?
        let receives: Bool
        let isMember: Bool
        let people: [String]
        let otherCount: Int
    }

    /// One category, with what its logins hold and never their values.
    struct Category: SidecarRow {
        /// its label
        let id: String
        let version: Int64
        let address: String
        let sites: [String]
        let moreSiteCount: Int
        let hasPassword: Bool
        let hasPasskey: Bool
        let hasCode: Bool
        let hasNotes: Bool
        let isPaused: Bool
        let unread: BurnerCount?
    }

    /// A live code that came by mail. One that a login makes shows in its
    /// category, after the unlock.
    struct Code: Equatable {
        let category: String
        let code: String
        /// as a person reads it
        let text: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarBurnerHome* value
    var body = SdkSidecarBurnerHomeNone
    var receiver: BurnerReceiver?
    /// an SdkSidecarMailIndexer* value, and an SdkSidecarBurnerAsk* one where
    /// none stands
    var indexer = ""
    var indexerAsk = SdkSidecarBurnerAskNone
    var isStorageFull = false
    /// an Owner or Admin turned mail off for the whole network: with `body`
    /// off, and with mail, whose lists stay
    var isTurnedOff = false
    /// a computer in a cloud receives the network's mail, nil once the person read
    /// it here
    var indexerNotice: IndexerNotice?
    /// when mail starts to come in here, nil for nothing to wait for
    var startsAt: Date?
    /// what stands between the person and an address in a network that is older
    /// than mail's rules, nil for nothing. Then neither `create` nor turning
    /// mail on is offered
    var rules: BurnerNetworkRules?
    /// the person's first address, nil once they have one
    var create: BurnerAddressForm?
    var newInbox: BurnerNewInbox?
    var canAddInbox = false
    /// the person's choice that their approval makes an address, nil where this
    /// device can't do that
    var sendWhenApproved: Bool?
    var canWrite = false
    var query = ""
    // of all of them, before a search
    var inboxCount = 0
    var groupCount = 0
    var categoryCount = 0
    var burnedCount = 0
    var inboxes = SidecarRows<Inbox>()
    var groups = SidecarRows<Inbox>()
    var categories = SidecarRows<Category>()
    var isBurnedOpen = false
    var burned = SidecarRows<Category>()
    var codes: [Code] = []
    // why a list couldn't be read, "" for one that was
    var inboxesErrorId = ""
    var groupsErrorId = ""
    var categoriesErrorId = ""
    var loginsErrorId = ""
    /// every saved login while mail is off, else those that no category holds
    var logins = SidecarRows<CategoryScreen.Login>()
    /// of all of those, before a search
    var loginCount = 0
    /// what opens the page that adds one, "" where none can be added
    var addLoginKey = ""
    /// mail was never on, so there is no place for a login yet
    var loginsNeedMail = false
}

/// The device the mail is on, where it isn't this one.
struct BurnerReceiver: Equatable {
    /// "" where it isn't known
    let name: String
    let isOnline: Bool
    let offlineSince: Date?
    let canPair: Bool
    let canStoreIndexer: Bool

    init(_ receiver: SdkSidecarMailReceiver) {
        name = receiver.name
        isOnline = receiver.online
        offlineSince = sidecarDate(millis: receiver.offlineSinceMillis)
        canPair = receiver.canPair
        canStoreIndexer = receiver.canStoreIndexer
    }

    var words: String {
        name.isEmpty ? sidecarText("burner_provider_other_device") : name
    }
}

/// Mail in a network that is older than mail's rules (sdk,
/// sidecar_mail_rules_older.go; owner decision 1241): nobody has an address
/// there until an Owner or Admin turns the rules on, once for everyone.
struct BurnerNetworkRules: Equatable {
    /// an SdkSidecarMailRules* value
    var stateId = ""
    var canTurnOn = false
    var isTurningOn = false
    /// devices of the network stop syncing until they are updated
    var isPausingDevices = false
    /// an SdkSidecarMailRulesError* value
    var errorId = SdkSidecarMailRulesErrorNone
}

/// A form that makes an address (sdk, sidecar_mail_address_form.go).
struct BurnerAddressForm: Equatable {
    let text: String
    /// rises where the text was set for the person: the field takes it then
    let fillNumber: Int64
    let suffix: String
    /// an SdkSidecarAddressCheck* value
    let check: String
    let isCreating: Bool
    /// an SdkSidecarAddressResult* value, and why it was refused
    let result: String
    let resultErrorId: String
    let canCreate: Bool

    init(_ form: SdkSidecarAddressForm) {
        text = form.text
        fillNumber = form.fillNumber
        suffix = form.suffix
        check = form.check
        isCreating = form.creating
        result = form.result
        resultErrorId = form.resultErrorId
        canCreate = form.canCreate
    }
}

struct BurnerNewInbox: Equatable {
    let form: BurnerAddressForm
    let displayName: String
    let isInAllInboxes: Bool
    /// an SdkSidecarNewInboxSettings* value
    let settings: String

    init?(_ inbox: SdkSidecarNewInbox) {
        guard let form = inbox.form else { return nil }
        self.form = BurnerAddressForm(form)
        displayName = inbox.displayName
        isInAllInboxes = inbox.inAllInboxes
        settings = inbox.settings
    }
}

final class BurnerHomeController: SidecarScreenController {
    private let home: SdkSidecarBurnerHomeViewController

    init?(_ source: SidecarSource) {
        guard let home = source.sidecar.openBurnerHomeViewController(source.api) else { return nil }
        self.home = home
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = home.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { home.start() }
    func stop() { home.stop() }
    func close() { home.close() }

    func read(after held: BurnerHomeScreen?) -> BurnerHomeScreen? {
        guard let snapshot = home.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? BurnerHomeScreen(), snapshot) { return next }
        // it didn't fit what is held: everything again
        return home.getSnapshotSince(0).flatMap { Self.next(BurnerHomeScreen(), $0) }
    }

    private static func next(_ held: BurnerHomeScreen, _ snapshot: SdkSidecarBurnerHomeSnapshot) -> BurnerHomeScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.body = snapshot.body
        next.receiver = snapshot.receiver.map(BurnerReceiver.init)
        next.indexer = snapshot.indexer
        next.indexerAsk = snapshot.indexerAsk
        next.isStorageFull = snapshot.storageFull
        next.isTurnedOff = snapshot.turnedOff
        next.indexerNotice = snapshot.indexerNotice.map(IndexerNotice.init)
        next.startsAt = sidecarDate(millis: snapshot.startsAtMillis)
        next.rules = snapshot.rules.map {
            .init(
                stateId: $0.stateId, canTurnOn: $0.canTurnOn, isTurningOn: $0.turningOn,
                isPausingDevices: 0 < $0.pausingCount || $0.pausingMore, errorId: $0.errorId
            )
        }
        next.create = snapshot.create.map(BurnerAddressForm.init)
        next.newInbox = snapshot.newInbox.flatMap(BurnerNewInbox.init)
        next.canAddInbox = snapshot.canAddInbox
        next.sendWhenApproved = snapshot.offersSendWhenApproved ? snapshot.sendWhenApproved : nil
        next.canWrite = snapshot.canWrite
        next.query = snapshot.query
        next.inboxCount = snapshot.inboxCount
        next.groupCount = snapshot.groupCount
        next.categoryCount = snapshot.categoryCount
        next.burnedCount = snapshot.burnedCount
        next.isBurnedOpen = snapshot.burnedOpen
        next.codes = burnerValues(snapshot.codes?.len()) { index in
            snapshot.codes?.get(index).map {
                .init(category: $0.categoryKey, code: $0.code, text: $0.codeText)
            }
        }
        next.inboxesErrorId = snapshot.inboxesErrorId
        next.groupsErrorId = snapshot.groupsErrorId
        next.categoriesErrorId = snapshot.categoriesErrorId
        next.loginsErrorId = snapshot.loginsErrorId
        next.loginCount = snapshot.loginCount
        next.addLoginKey = snapshot.addLoginKey
        next.loginsNeedMail = snapshot.loginsNeedMail
        let fits = next.inboxes.apply(snapshot.inboxList) { snapshot.inboxes?.get($0).map(inbox) }
            && next.groups.apply(snapshot.groupList) { snapshot.groups?.get($0).map(inbox) }
            && next.categories.apply(snapshot.categoryList) { snapshot.categories?.get($0).map(category) }
            && next.burned.apply(snapshot.burnedList) { snapshot.burned?.get($0).map(category) }
            && next.logins.apply(snapshot.loginList) { snapshot.logins?.get($0).map(CategoryController.login) }
        return fits ? next : nil
    }

    private static func inbox(_ row: SdkSidecarBurnerInboxRow) -> BurnerHomeScreen.Inbox {
        .init(
            id: row.key,
            version: row.version,
            kind: row.kind,
            address: row.address,
            name: row.name,
            unread: row.unread.map(BurnerCount.init),
            receives: row.receives,
            isMember: row.you,
            people: row.people.map(sidecarStrings) ?? [],
            otherCount: row.othersCount
        )
    }

    private static func category(_ row: SdkSidecarBurnerCategoryRow) -> BurnerHomeScreen.Category {
        .init(
            id: row.key,
            version: row.version,
            address: row.address,
            sites: row.sites.map(sidecarStrings) ?? [],
            moreSiteCount: row.moreSitesCount,
            hasPassword: row.hasPassword,
            hasPasskey: row.hasPasskey,
            hasCode: row.hasCode,
            hasNotes: row.hasNotes,
            isPaused: row.paused,
            unread: row.unread.map(BurnerCount.init)
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { home.refresh() }

    func turnOnRules() { home.turnOnMailRules() }

    /// The person read this very notice: a newer one is shown again.
    func dismiss(_ notice: IndexerNotice) { home.dismissIndexerNotice(notice.key) }

    func editName(_ text: String) { home.editName(text) }
    func checkNameAgain() { home.checkNameAgain() }
    func createAddress() { home.createAddress() }

    func openNewInbox() { home.openNewInbox() }
    func closeNewInbox() { home.closeNewInbox() }
    func editNewInbox(_ text: String) { home.editNewInbox(text) }
    func checkNewInboxAgain() { home.checkNewInboxAgain() }
    func setNewInboxSettings(displayName: String, isInAllInboxes: Bool) {
        home.setNewInboxSettings(displayName, inAllInboxes: isInAllInboxes)
    }
    func createInbox() { home.createInbox() }
    func saveNewInboxSettings() { home.saveNewInboxSettings() }

    func setSendWhenApproved(_ isOn: Bool) { home.setSendWhenApproved(isOn) }

    func search(_ query: String) { home.search(query) }
    func loadMoreCategories() { home.loadMoreCategories() }
    func setBurnedOpen(_ isOpen: Bool) { home.setBurnedOpen(isOpen) }
    func loadMoreBurned() { home.loadMoreBurned() }
    func loadMoreLogins() { home.loadMoreLogins() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarBurnerHomeListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func burnerHomeChanged() { changed() }
}
