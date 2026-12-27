//
//  SidecarShellController.swift
//  URnetwork
//
//  The sdk's shell controller read into plain values for SidecarShell.
//

import Foundation
import URnetworkSdk

final class SidecarShellController: SidecarScreenController {

    /// what a phone's connection hands to the sdk's host (SidecarHost)
    let shell: SdkSidecarShellViewController

    /// Opens the shell over a network space's api, closed until the sdk has an
    /// answer for the sign-in it holds.
    init?(api: SdkApi) {
        guard let shell = api.openSidecarShellViewController() else { return nil }
        self.shell = shell
        shell.setBuild(SidecarShellBuild.hasDeveloperSwitch, testChannel: BetaChannel.testChannelBuild)
        shell.setDeveloperShell(SidecarShellBuild.isDeveloperShellOn)
    }

    // MARK: SidecarScreenController

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = shell.add(SidecarShellChanged(changed))
        return { sub?.close() }
    }

    func start() {
        shell.start()
    }

    func stop() {
        shell.stop()
    }

    func close() {
        shell.close()
    }

    func read(after held: SidecarShellScreen?) -> SidecarShellScreen? {
        guard let snapshot = shell.getSnapshotSince(held?.version ?? 0) else { return nil }
        return SidecarShellScreen(snapshot)
    }

    // MARK: what the app tells it and asks it

    /// The sign-in held now, 0 signed out. For setBeta.
    var signInId: Int64 {
        shell.getSignInId()
    }

    /// Exact at once when a sign-in ends or is replaced, before the snapshot
    /// follows.
    var isOpen: Bool {
        shell.isOpen()
    }

    /// The snapshot is the answer for the sign-in held now; never signed out.
    var isSettled: Bool {
        shell.isSettled()
    }

    func refreshAvailability() {
        shell.refreshAvailability()
    }

    func setDeveloperShell(_ on: Bool) {
        shell.setDeveloperShell(on)
    }

    func setBeta(_ stateId: String, signInId: Int64) {
        shell.setBeta(stateId, signInId: signInId)
    }

    func setForeground(_ foreground: Bool) {
        shell.setForeground(foreground)
    }

    func attach(_ sidecar: SdkSidecar?) {
        shell.attach(sidecar)
    }

    func land(_ link: String) -> SidecarShellLanding? {
        shell.land(link).map(SidecarShellLanding.init)
    }

    func landSurvey() -> SidecarShellLanding? {
        shell.landSurvey().map(SidecarShellLanding.init)
    }

    func tap(on tapped: MainNavigationTab, selected: MainNavigationTab, isAtHome: Bool) -> SidecarTabTap? {
        SidecarTabTap(rawValue: shell.tabTap(selected.rawValue, tappedTabId: tapped.rawValue, atRoot: isAtHome))
    }

    func tab(afterGateChange selected: MainNavigationTab) -> MainNavigationTab? {
        MainNavigationTab(rawValue: shell.tab(afterGateChange: selected.rawValue))
    }
}

/// Links that open the app at one of its sections: https://ur.io/app/burner
/// and urnetwork://open/burner, and the same for bot, support and account.
enum SidecarSectionLink {
    /// The section an address means, an SdkSidecarShellTab… name; nil for any
    /// other address. The sdk has the rule, the same for every app. The rest
    /// of the address is never used, shown or logged: a sign-in's code can be
    /// in it.
    static func section(of url: URL) -> String? {
        let sectionId = SdkSidecarShellSectionForAddress(url.absoluteString)
        return sectionId.isEmpty ? nil : sectionId
    }
}

/// The build's own facts, which the gate is told.
enum SidecarShellBuild {
    /// The Developer screen has the switch that opens the shell by hand: in a
    /// debug build alone, and never in the beta's, where early access opens it.
    static var hasDeveloperSwitch: Bool {
        #if DEBUG
        return !BetaChannel.testChannelBuild
        #else
        return false
        #endif
    }

    private static let developerShellKey = "sidecarDeveloperShell"

    /// The switch's position, which only the app can keep.
    static var isDeveloperShellOn: Bool {
        hasDeveloperSwitch && UserDefaults.standard.bool(forKey: developerShellKey)
    }

    static func setDeveloperShell(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: developerShellKey)
    }
}

/// The controller's listener, on an sdk thread.
private final class SidecarShellChanged: NSObject, SdkSidecarShellListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func shellChanged() {
        changed()
    }
}

extension SidecarShellScreen {
    init(_ snapshot: SdkSidecarShellSnapshot) {
        var tabs: [Tab] = []
        if let list = snapshot.tabs {
            for index in 0..<list.len() {
                // a tab this build doesn't know has nothing to draw
                guard let tab = list.get(index), let id = MainNavigationTab(rawValue: tab.id_) else { continue }
                tabs.append(Tab(
                    id: id,
                    screenId: tab.screenId,
                    badge: tab.hasBadge ? Self.badge(count: tab.badgeCount, over: tab.badgeOver) : nil,
                    isWorking: tab.working,
                    needsYou: tab.needsYou
                ))
            }
        }
        var areas: [String: Area] = [:]
        if let list = snapshot.areas {
            for index in 0..<list.len() {
                guard let area = list.get(index) else { continue }
                areas[area.id_] = Area(stateId: area.stateId, reasonId: area.reasonId)
            }
        }
        self.init(
            version: snapshot.version,
            isOpen: snapshot.open,
            // only the sidecar's bar is titled
            isPreview: snapshot.titled && !snapshot.open,
            tabs: tabs.isEmpty ? Self.closed.tabs : tabs,
            settingsGroups: Self.groups(snapshot.settingsRows),
            areas: areas,
            bar: snapshot.bar.flatMap(SidecarMigrationBar.init),
            warning: SidecarShellWarning(rawValue: snapshot.warningId),
            updateRequired: snapshot.updateRequired,
            deviceLimit: snapshot.deviceLimit.map(LimitLine.init),
            opensStorageJoin: snapshot.opensStorageJoin
        )
    }

    private static func groups(_ list: SdkSidecarShellRowList?) -> [Group] {
        var groups: [Group] = []
        guard let list else { return groups }
        for index in 0..<list.len() {
            guard let row = list.get(index) else { continue }
            // the rows of one group are together
            if groups.last?.id != row.groupId {
                groups.append(Group(id: row.groupId, rows: []))
            }
            groups[groups.count - 1].rows.append(
                Row(id: row.id_, isEnabled: row.enabled, reasonId: row.reasonId)
            )
        }
        return groups
    }
}

extension SidecarMigrationBar {
    /// Nil for no bar, and for a kind this build doesn't know.
    init?(_ bar: SdkSidecarShellBar) {
        guard let kind = Kind(rawValue: bar.kindId) else { return nil }
        self.init(
            kind: kind,
            repoCount: bar.repoCount,
            byteCount: bar.byteCount,
            movedByteCount: bar.movedByteCount,
            holderName: bar.holderName,
            destinationName: bar.destinationName,
            skippedRepoNames: bar.skippedRepoNames.map(sidecarStrings) ?? [],
            endsAt: sidecarDate(millis: bar.endsAtMillis),
            action: Action(rawValue: bar.actionId),
            screenId: bar.screenId
        )
    }
}

extension SidecarShellLanding {
    init(_ landing: SdkSidecarShellLanding) {
        self.init(
            tab: MainNavigationTab(rawValue: landing.tabId),
            isTap: landing.tap,
            screenIds: landing.screenIds.map(sidecarStrings) ?? [],
            itemId: landing.itemId,
            isOnce: landing.once
        )
    }
}
