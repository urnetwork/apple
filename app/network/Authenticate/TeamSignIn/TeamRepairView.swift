//
//  TeamRepairView.swift
//  URnetwork
//
//  An Owner's repair of their Team's own sign-in, from the sign-in pages or from
//  where they switch networks: the Team takes its provider's sign-in alone, and
//  that provider keeps them out. They are signed in to nothing of the Team, so it shows the provider and what can be
//  done about it, once and within minutes, and leads nowhere but back.
//

import SwiftUI
import URnetworkSdk

struct TeamRepairScreen: SidecarScreenValue {
    /// the client's secret that was typed
    var holdsOnceGiven: Bool { change?.hasSecret == true }

    var version: Int64 = 0
    /// an SdkTeamRepair*
    var stateId = SdkTeamRepairReading
    /// written by a person
    var networkName = ""
    var providers: [TeamProvider] = []
    var canRenew = false
    var canRemove = false
    var canNotRequire = false
    /// why neither of the last two is offered, "" for no reason
    var reasonId = ""
    var change: TeamProviderChange?
    /// an SdkTeamRepairNext* once something was done, else ""
    var nextId = ""
    var errorId = ""

    var title: String { sidecarText("team_repair_title", sidecarName(networkName)) }

    var isOver: Bool { stateId == SdkTeamRepairEnded }

    /// Why this page is here, or that it ended.
    var intro: String {
        guard isOver else { return sidecarText("team_repair_why", sidecarName(networkName)) }
        return errorId == SdkTeamRepairErrorRefused ? sidecarText("team_repair_refused") : sidecarText("team_repair_expired")
    }

    /// How the person signs in after what they did; nil before that.
    var next: String? {
        switch nextId {
        case SdkTeamRepairNextTeam: return sidecarText("team_repair_next_team")
        case SdkTeamRepairNextOwn: return sidecarText("team_repair_next_own")
        default: return nil
        }
    }

    var reason: String? {
        reasonId == SdkTeamRepairErrorOtherOwner ? sidecarText("team_repair_other_owner") : nil
    }
}

final class TeamRepairController: SidecarScreenController {
    private let repair: SdkTeamRepairViewController

    /// Nil where the last refusal gave no repair. It is given once.
    init?(_ api: SdkApi) {
        guard let repair = api.openTeamRepairViewController() else { return nil }
        self.repair = repair
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = repair.add(TeamRepairChanges(changed))
        return { sub?.close() }
    }

    func start() { repair.start() }
    func stop() { repair.stop() }
    func close() { repair.close() }

    func read(after held: TeamRepairScreen?) -> TeamRepairScreen? {
        guard let snapshot = repair.getSnapshotSince(held?.version ?? 0) else { return nil }
        return TeamRepairScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            networkName: snapshot.networkName,
            providers: TeamProvider.all(snapshot.providers),
            canRenew: snapshot.canRenew,
            canRemove: snapshot.canRemove,
            canNotRequire: snapshot.canNotRequire,
            reasonId: snapshot.reasonId,
            change: snapshot.change.map { TeamProviderChange($0) },
            nextId: snapshot.nextId,
            errorId: snapshot.errorId
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { repair.refresh() }
    func askRenew(_ provider: TeamProvider) { repair.openRenew(provider.id) }
    func askRemove(_ provider: TeamProvider) { repair.openRemove(provider.id) }
    func askNotRequire() { repair.openNotRequire() }
    func set(_ change: TeamProviderChange, clientSecret: String) {
        repair.setNewSecret(change.id, clientSecret: clientSecret)
    }
    func confirm(_ change: TeamProviderChange) { repair.confirmChange(change.id) }
    func close(_ change: TeamProviderChange) { repair.closeChange(change.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamRepairChanges: NSObject, SdkTeamRepairViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamRepairChanged() {
        changed()
    }
}

struct TeamRepairPage: View {
    @Environment(\.presentationActive) private var presentationActive
    @StateObject private var holder = SidecarScreenHolder<SdkApi, TeamRepairController> { TeamRepairController($0) }
    @State private var isOnScreen = false

    let api: SdkApi
    var backLabel = String(localized: "Sign in")
    /// to where it was opened, the only way from here
    let back: () -> Void

    var body: some View {
        let controller = holder.controller
        TeamRepairContent(screen: holder.screen ?? TeamRepairScreen(), controller: controller, backLabel: backLabel, back: back)
            .onAppear {
                isOnScreen = true
                follow(isActive: presentationActive)
            }
            .onDisappear {
                isOnScreen = false
                follow(isActive: presentationActive)
            }
            // no typed secret stays behind the app's back
            .onChange(of: presentationActive) { follow(isActive: $0) }
    }

    private func follow(isActive: Bool) {
        holder.follow(api, id: ObjectIdentifier(api), isShown: isOnScreen && isActive)
    }
}

private struct TeamRepairContent: View {
    let screen: TeamRepairScreen
    let controller: TeamRepairController?
    let backLabel: String
    let back: () -> Void

    var body: some View {
        KitScreen(title: sidecarText("team_identity_provider")) {
            if screen.networkName.isEmpty {
                KitSection { KitSkeleton(count: 2) }
            } else {
                KitSection {
                    KitPlainText(text: screen.title)
                        .accessibilityAddTraits(.isHeader)
                }
                KitSection { KitPlainText(text: screen.intro) }
                KitPageNote(screen.next)
                content
            }
        }
        .kitFoot(isShown: screen.isOver || screen.next != nil) {
            KitButton(
                action: KitAction(label: backLabel, run: back), weight: .primary, isFullWidth: true
            )
        }
        .kitOnChange(of: screen.next ?? "") { KitAnnouncement.say($0) }
        .sheetOffTheFold(isPresented: Binding(
            get: { screen.change != nil },
            set: { isShown in
                if !isShown { screen.change.map { controller?.close($0) } }
            }
        )) {
            if let change = screen.change {
                TeamProviderChangeSheet(
                    change: change,
                    setSecret: { controller?.set(change, clientSecret: $0) },
                    confirm: { controller?.confirm(change) },
                    close: { controller?.close(change) }
                )
                .id(change.id)
                .environmentObject(ThemeManager.sheet)
            }
        }
        .kitOnChange(of: screen.change?.stateId ?? "") { stateId in
            // the page says what was done, and what comes next
            if stateId == SdkSidecarTeamStepDone, let change = screen.change {
                controller?.close(change)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch screen.stateId {
        case SdkTeamRepairReading:
            KitSection { KitSkeleton(count: 2) }
        case SdkTeamRepairFailed:
            KitSection {
                KitMessage(
                    text: sidecarText("team_failed"),
                    action: KitAction(label: String(localized: "Retry")) { controller?.refresh() }
                )
            }
        case SdkTeamRepairReady:
            ForEach(screen.providers) { provider in
                KitSection {
                    KitGroup { rows(of: provider) }
                }
            }
            if screen.canNotRequire {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_provider_require"),
                            end: .toggle(isOn: true) { _ in controller?.askNotRequire() },
                            isWhole: true
                        )
                    }
                }
            }
            KitPageNote(screen.reason)
        default:
            // it ended, which the page says
            EmptyView()
        }
    }

    @ViewBuilder
    private func rows(of provider: TeamProvider) -> some View {
        KitRow(
            title: sidecarAddress(provider.issuer),
            supporting: provider.facts(among: screen.providers.count, isRequired: false),
            isWhole: true
        )
        if screen.canRenew, provider.canRenew {
            KitRow(title: sidecarText("team_provider_renew"), end: .go(), action: { controller?.askRenew(provider) })
        }
        if screen.canRemove {
            KitRow(title: sidecarText("team_provider_remove"), end: .go(), action: { controller?.askRemove(provider) })
        }
    }
}
