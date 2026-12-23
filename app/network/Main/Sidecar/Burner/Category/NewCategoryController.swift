//
//  NewCategoryController.swift
//  URnetwork
//
//  New category as plain values: a fresh address for a site, or one the
//  person has (DESIGN-UI B8; sdk,
//  sidecar_mail_new_category_view_controller.go).
//

import Foundation
import URnetworkSdk

struct NewCategoryScreen: SidecarScreenValue {
    struct Created: Equatable {
        let label: String
        let address: String
        /// the address stands and its login doesn't yet
        let isLoginMissing: Bool
        let hasPassword: Bool
        let canAddPassword: Bool
        let passwordTask: BurnerTask
    }

    /// A category the person has.
    struct Choice: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let address: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// set where the mail is on another device that this one can't read
    var elsewhere: BurnerReceiver?
    var vaultErrorId = ""
    var canCreate = false
    var task = BurnerTask()
    var created: Created?
    var choices = SidecarRows<Choice>()
    var canSearch = false
}

final class NewCategoryController: SidecarScreenController {
    private let category: SdkSidecarNewCategoryViewController

    init?(_ source: SidecarSource) {
        guard let category = source.sidecar.openNewCategoryViewController(source.api) else { return nil }
        self.category = category
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = category.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { category.start() }
    func stop() { category.stop() }
    func close() { category.close() }

    func read(after held: NewCategoryScreen?) -> NewCategoryScreen? {
        guard let snapshot = category.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? NewCategoryScreen(), snapshot) { return next }
        return category.getSnapshotSince(0).flatMap { Self.next(NewCategoryScreen(), $0) }
    }

    private static func next(_ held: NewCategoryScreen, _ snapshot: SdkSidecarNewCategorySnapshot) -> NewCategoryScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.elsewhere = snapshot.receiver.flatMap {
            $0.mode == SdkSidecarMailPlaceElsewhere ? BurnerReceiver($0) : nil
        }
        next.vaultErrorId = snapshot.vaultErrorId
        next.canCreate = snapshot.canCreate
        next.task = BurnerTask(snapshot.task)
        next.created = snapshot.created.map {
            .init(
                label: $0.label,
                address: $0.address,
                isLoginMissing: $0.loginMissing,
                hasPassword: $0.hasPassword,
                canAddPassword: $0.canAddPassword,
                passwordTask: BurnerTask($0.passwordTask)
            )
        }
        next.canSearch = snapshot.canSearch
        let fits = next.choices.apply(snapshot.choiceList) { index in
            snapshot.choices?.get(index).map {
                .init(id: $0.key, version: $0.version, name: $0.name, address: $0.address)
            }
        }
        return fits ? next : nil
    }

    /// The password drawn for the new login, read as it is drawn and kept
    /// nowhere.
    func newPassword() -> String { category.newPassword() }

    // MARK: what the person does. Each returns at once

    func retry() { category.refresh() }
    func editSite(_ text: String) { category.editSite(text) }
    func create() { category.create() }
    func addPassword() { category.addPassword() }
    func search(_ query: String) { category.search(query) }
    func loadMore() { category.loadMore() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarNewCategoryListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func newCategoryChanged() { changed() }
}
