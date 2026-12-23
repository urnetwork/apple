//
//  SidecarAccountList.swift
//  URnetwork
//
//  Account's list with the five tabs, as the sdk's controller says it: which
//  rows show, in their groups and their order, what each says at its end, and
//  the pages behind its first row, Account
//  (sidecar_account_rows_view_controller.go). One for the app, which
//  SidecarShell keeps on the sign-in and the Sidecar, so every window shows
//  the same rows and the list is there when Account opens again.
//

import Combine
import Foundation
import URnetworkSdk

@MainActor
final class SidecarAccountList: ObservableObject {

    /// Nil before the first answer for this sign-in.
    @Published private(set) var screen: SidecarAccountListScreen?

    private typealias Holder = SidecarScreenHolder<SdkApi, SidecarAccountListController>
    private let holder = Holder { SidecarAccountListController(api: $0) }
    private var subscription: AnyCancellable?

    private var api: SdkApi?
    private var id: AnyHashable?
    /// the windows that show the list
    private var viewers: Set<UUID> = []

    // what the controller is told, kept for the one that opens next
    private var sidecar: SdkSidecar?
    private var isPreview = false
    private var isBeta = false

    init() {
        subscription = holder.$screen
            .sink { [weak self] screen in
                self?.take(screen)
            }
    }

    /// The network space's api and the sign-in it holds, none signed out. A
    /// controller is one sign-in's.
    func follow(_ api: SdkApi?, id: AnyHashable?) {
        self.api = api
        self.id = id
        follow()
    }

    func attach(_ sidecar: SdkSidecar?) {
        self.sidecar = sidecar
        holder.controller?.attach(sidecar)
    }

    /// The early access preview's bar has no Leaderboard: the list is that row
    /// alone.
    func setPreview(_ on: Bool) {
        guard isPreview != on else { return }
        isPreview = on
        holder.controller?.setPreview(on)
    }

    /// Whether this account has a place in early access, which the Beta row
    /// opens.
    func setBeta(_ on: Bool) {
        guard isBeta != on else { return }
        isBeta = on
        holder.controller?.setBeta(on)
    }

    /// The row to mark while the page `pageId` shows beside the list: a row's
    /// own name, or a row of Settings'. Nil for none.
    func row(for pageId: String) -> String? {
        holder.controller?.row(for: pageId)
    }

    /// The list shows in the window `viewer`. Its first appearance in any
    /// reads the values again.
    func setShown(_ isShown: Bool, in viewer: UUID) {
        if isShown {
            viewers.insert(viewer)
        } else {
            viewers.remove(viewer)
        }
        follow()
    }

    private func follow() {
        holder.follow(api, id: id, isShown: !viewers.isEmpty)
    }

    private func take(_ next: SidecarAccountListScreen?) {
        let isFirst = screen == nil && next != nil
        screen = next
        if isFirst {
            // its controller has just opened, and was told nothing yet
            holder.controller?.setPreview(isPreview)
            holder.controller?.setBeta(isBeta)
            holder.controller?.attach(sidecar)
        }
    }
}

struct SidecarAccountListScreen: SidecarScreenValue, Equatable {

    /// The rows of one group, which has no title: a space is between two.
    struct Group: Equatable, Identifiable {
        /// an SdkSidecarAccountGroup… name
        let id: String
        var rows: [Row]
    }

    struct Row: Equatable, Identifiable {
        /// an SdkSidecarAccountRow… name
        let id: String
        /// this build has the row's page
        var isEnabled = true
        var value = Value.none
    }

    /// What a row says at its end.
    enum Value: Equatable {
        /// nothing, or something this build doesn't know
        case none
        /// the first read is on its way
        case loading
        /// the place the network's score projects to, from 1
        case projected(Int64)
        /// admissions to the team that wait for the person
        case waiting(Int64)
        /// a name a person wrote
        case name(String)
        /// devices that tell their lists
        case devices(Int64)
    }

    var version: Int64
    var groups: [Group]
    /// the pages behind the row Account
    var pages: [Row]
}

final class SidecarAccountListController: SidecarScreenController {

    private let list: SdkSidecarAccountRowsViewController

    init?(api: SdkApi) {
        #if os(macOS)
        let app = SdkSidecarAccountAppMac
        #else
        let app = SdkSidecarAccountAppIos
        #endif
        guard let list = api.openSidecarAccountRowsViewController(app) else { return nil }
        self.list = list
        list.setDeveloperOptions(SidecarShellBuild.hasDeveloperRow)
    }

    // MARK: SidecarScreenController

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = list.add(SidecarAccountListChanged(changed))
        return { sub?.close() }
    }

    func start() {
        list.start()
    }

    func stop() {
        list.stop()
    }

    func close() {
        list.close()
    }

    func read(after held: SidecarAccountListScreen?) -> SidecarAccountListScreen? {
        guard let snapshot = list.getSnapshotSince(held?.version ?? 0) else { return nil }
        return SidecarAccountListScreen(snapshot)
    }

    // MARK: what the app tells it

    func attach(_ sidecar: SdkSidecar?) {
        list.attach(sidecar)
    }

    func setPreview(_ on: Bool) {
        list.setPreview(on)
    }

    func setBeta(_ on: Bool) {
        list.setBeta(on)
    }

    func row(for pageId: String) -> String? {
        let row = list.row(forPage: pageId)
        return row.isEmpty ? nil : row
    }
}

/// The controller's listener, on an sdk thread.
private final class SidecarAccountListChanged: NSObject, SdkSidecarAccountRowsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func accountRowsChanged() {
        changed()
    }
}

extension SidecarAccountListScreen {
    init(_ snapshot: SdkSidecarAccountRowsSnapshot) {
        var groups: [Group] = []
        for row in Self.rows(snapshot.rows) {
            // the rows of one group are together
            if groups.last?.id != row.groupId {
                groups.append(Group(id: row.groupId, rows: []))
            }
            groups[groups.count - 1].rows.append(Row(row))
        }
        self.init(version: snapshot.version, groups: groups, pages: Self.rows(snapshot.pageRows).map { Row($0) })
    }

    private static func rows(_ list: SdkSidecarAccountRowList?) -> [SdkSidecarAccountRow] {
        guard let list else { return [] }
        return (0..<list.len()).compactMap { list.get($0) }
    }
}

private extension SidecarAccountListScreen.Row {
    init(_ row: SdkSidecarAccountRow) {
        self.init(id: row.id_, isEnabled: row.enabled, value: SidecarAccountListScreen.Value(row))
    }
}

private extension SidecarAccountListScreen.Value {
    init(_ row: SdkSidecarAccountRow) {
        switch row.valueId {
        case SdkSidecarAccountValueLoading:
            self = .loading
        case SdkSidecarAccountValueProjected:
            self = .projected(row.count)
        case SdkSidecarAccountValueWaiting:
            self = .waiting(row.count)
        case SdkSidecarAccountValueTeamName:
            self = .name(row.name)
        case SdkSidecarAccountValueDevices:
            self = .devices(row.count)
        default:
            // a team that could be made is the Team page's to offer
            self = .none
        }
    }
}
