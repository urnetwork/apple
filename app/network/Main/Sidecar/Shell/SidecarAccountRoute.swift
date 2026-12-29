//
//  SidecarAccountRoute.swift
//  URnetwork
//
//  The sidecar's pages in Account's stack, whose other pages are the shipped
//  app's: one case an area, whose own routes and pages are in its folder. An
//  area adds a page to its own route and never edits this file.
//

import SwiftUI
import URnetworkSdk

enum SidecarAccountRoute: Hashable {
    // the rows of Account
    /// the person's own pages: Profile, Sessions, API keys and Referrals
    case account
    case leaderboard
    case computeBalance(ComputeBalanceRoute)
    case team(TeamRoute)
    case bridge(BridgeRoute)
    case connectedApps(ConnectedAppsRoute)
    case plans(PlansRoute)
    case storage(StorageRoute)
    /// machines in the person's own cloud
    case cloud(CloudRoute)
    /// where the app connects: Connect's list of locations and providers
    case network
    // the rows in Settings
    case approvals(ApprovalsRoute)
    case models(ModelsRoute)
    case privacy(PrivacyRoute)
    case otherDevices(OtherDevicesRoute)
    case calendars(CalendarsRoute)
    case memory(MemoryRoute)
    case connectedServices(ConnectedServicesRoute)
    case agents(AgentsRoute)
    /// the settings that wait for the person since a device was removed
    case settingsToConfirm
    /// "Rate URnetwork": the survey, while the conversation has its tab
    case survey
}

/// What a page in Account's stack opens others with, handed to it by its area.
struct SidecarAccountOpen {
    /// opens any page of Account over this one
    let page: (AccountNavigationPath) -> Void
    /// leaves this page, for the ones that end
    let back: () -> Void

    func callAsFunction(_ route: SidecarAccountRoute) {
        page(.sidecar(route))
    }
}

struct SidecarAccountPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let route: SidecarAccountRoute
    let open: SidecarAccountOpen
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    let providerListStore: ProviderListStore
    /// shows the Connect tab
    let openConnect: () -> Void

    var body: some View {
        switch route {
        case .account:
            SidecarPersonPage(urApiService: urApiService, open: open.page)
        case .leaderboard:
            LeaderboardView(api: urApiService, device: device, isPushed: true)
        case .computeBalance(let route):
            ComputeBalanceArea(route: route, open: open)
        case .team(let route):
            TeamArea(route: route, open: open)
        case .bridge(let route):
            BridgeArea(route: route, open: open)
        case .connectedApps(let route):
            ConnectedAppsArea(route: route, open: open)
        case .plans(let route):
            PlansArea(route: route, open: open)
        case .storage(let route):
            StorageArea(route: route, open: open)
        case .cloud(let route):
            CloudArea(route: route, open: open)
        case .network:
            SidecarNetworkPage(providerListStore: providerListStore, openConnect: openConnect)
        case .approvals(let route):
            ApprovalsArea(route: route, open: open)
        case .models(let route):
            ModelsArea(route: route, open: open)
        case .privacy(let route):
            PrivacyArea(route: route, open: open)
        case .otherDevices(let route):
            OtherDevicesArea(route: route, open: open)
        case .calendars(let route):
            CalendarsArea(route: route, open: open)
        case .memory(let route):
            MemoryArea(route: route, open: open)
        case .connectedServices(let route):
            ConnectedServicesArea(route: route, open: open)
        case .agents(let route):
            AgentsArea(route: route, open: open)
        case .settingsToConfirm:
            SettingsToConfirmView()
        case .survey:
            FeedbackView(urApiService: urApiService, isPushed: true)
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        }
    }
}

extension AccountNavigationPath {

    var isComputeBalance: Bool {
        if case .sidecar(.computeBalance) = self {
            return true
        }
        return false
    }

    /// The page of Account a link names (SidecarShellLanding.screenIds), or
    /// nil for one that isn't a page of it.
    init?(screenId: String, itemId: String = "") {
        switch screenId {
        case SdkSidecarShellScreenApproval:
            self = .sidecar(.approvals(.waiting(approvalId: itemId)))
        case SdkSidecarShellScreenTeamProjects:
            self = .sidecar(.team(.projects))
        case SdkSidecarShellScreenSettings:
            self = .settings
        case SdkSidecarShellScreenWidgets:
            self = .widgets
        case SdkSidecarShellScreenLeaderboard:
            self = .sidecar(.leaderboard)
        case SdkSidecarShellScreenSurvey:
            self = .sidecar(.survey)
        case SdkSidecarShellScreenStorage:
            self = .sidecar(.storage(.home))
        case SdkSidecarShellScreenStorageMove:
            self = .sidecar(.storage(.move))
        case SdkSidecarShellScreenNetworkName:
            self = .names(.home)
        default:
            return nil
        }
    }
}

extension SidecarMigrationBar {
    /// The page of Account that its button opens, nil for none. An offer is no
    /// move yet: its page looks for it, as from Storage.
    var page: AccountNavigationPath? {
        kind == .offer ? .sidecar(.storage(.moveTo(.pro))) : AccountNavigationPath(screenId: screenId)
    }
}
