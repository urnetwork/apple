//
//  SidecarAccountRows.swift
//  URnetwork
//
//  Account's list while the sidecar's tabs show (DESIGN-UI A1): the shipped
//  rows and the sidecar's in one list, whose rows, groups and order are the
//  sdk's (SidecarAccountList). What a row is called, its icon and the page it
//  opens are here.
//

import SwiftUI

/// A row by its sdk name (SdkSidecarAccountRow…).
enum SidecarAccountRow: String, CaseIterable {
    case leaderboard
    case computeBalance = "compute_balance"
    case team
    case bridge
    case connectedApps = "connected_apps"
    case plans
    case storage
    // the pages Account had before
    case beta
    case profile
    case sessions
    case apiKeys = "api_keys"
    case referrals
    case widgets
    case extenders
    case review
    case checkIp = "check_ip"
    // the app's group
    case network
    case earnings
    case settings
    case developer

    var title: String {
        switch self {
        case .leaderboard:
            return String(localized: "Leaderboard")
        case .computeBalance:
            return sidecarText("account_compute_balance")
        case .team:
            return sidecarText("account_team")
        case .bridge:
            return sidecarText("account_bridge")
        case .connectedApps:
            return sidecarText("account_connected_apps")
        case .plans:
            return sidecarText("account_plans")
        case .storage:
            return sidecarText("account_storage")
        case .beta:
            return String(localized: "Beta")
        case .profile:
            return String(localized: "Profile")
        case .sessions:
            return String(localized: "Sessions")
        case .apiKeys:
            return String(localized: "API keys")
        case .referrals:
            return String(localized: "Referrals")
        case .widgets:
            return String(localized: "Widgets")
        case .extenders:
            return String(localized: "Extenders")
        case .review:
            return String(localized: "Review URnetwork")
        case .checkIp:
            return String(localized: "Check my IP")
        case .network:
            return String(localized: "Network")
        case .earnings:
            return String(localized: "Earnings")
        case .settings:
            return String(localized: "Settings")
        case .developer:
            return String(localized: "Developer")
        }
    }

    /// The page the row opens; nil for one that opens outside the app.
    var page: AccountNavigationPath? {
        switch self {
        case .leaderboard:
            return .sidecar(.leaderboard)
        case .computeBalance:
            return .sidecar(.computeBalance(.home))
        case .team:
            return .sidecar(.team(.home))
        case .bridge:
            return .sidecar(.bridge(.home))
        case .connectedApps:
            return .sidecar(.connectedApps(.home))
        case .plans:
            return .sidecar(.plans(.home))
        case .storage:
            return .sidecar(.storage(.home))
        case .beta:
            return .beta
        case .profile:
            return .profile
        case .sessions:
            return .sessions
        case .apiKeys:
            return .apiKeys
        case .referrals:
            return .referrals
        case .widgets:
            return .widgets
        case .extenders:
            return .extenders
        case .review, .checkIp:
            return nil
        case .network:
            return .sidecar(.network)
        case .earnings:
            return .earnings
        case .settings:
            return .settings
        case .developer:
            return .developer
        }
    }

    /// The shipped rows' own icons, and SF Symbols for the others.
    var icon: Image {
        switch self {
        case .leaderboard:
            return Image(systemName: "chart.line.uptrend.xyaxis")
        case .computeBalance:
            return Image(systemName: "creditcard")
        case .team:
            return Image(systemName: "person.3")
        case .bridge:
            return Image(systemName: "point.3.connected.trianglepath.dotted")
        case .connectedApps:
            return Image(systemName: "square.grid.2x2")
        case .plans:
            return Image(systemName: "rectangle.stack.person.crop")
        case .storage:
            return Image(systemName: "externaldrive")
        case .beta, .profile:
            return Image("ur.symbols.user.circle")
        case .sessions:
            return Image("ur.symbols.session.face")
        case .apiKeys:
            return Image("ur.symbols.api.key")
        case .referrals:
            return Image("ur.symbols.heart")
        case .widgets:
            return Image("ur.symbols.widgets")
        case .extenders:
            return Image("ur.symbols.extenders")
        case .review:
            return Image(systemName: "pencil")
        case .checkIp:
            return Image(systemName: "dot.scope")
        case .network:
            return Image(systemName: "globe")
        case .earnings:
            return Image("ur.symbols.wallet")
        case .settings:
            return Image("ur.symbols.sliders")
        case .developer:
            return Image(systemName: "hammer")
        }
    }

    /// A guest makes an account before this page opens, as in the shipped
    /// list.
    var needsAccount: Bool {
        switch self {
        case .profile, .sessions, .apiKeys, .referrals, .earnings, .settings:
            return true
        default:
            return false
        }
    }
}

/// The rows, in their groups, in the shipped rows' look.
struct SidecarAccountRows: View {
    @EnvironmentObject private var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @ObservedObject private var betaChannel = BetaChannelGate.shared
    @Environment(\.presentationActive) private var presentationActive
    @State private var isOnScreen = false
    @State private var viewer = UUID()

    @ObservedObject var list: SidecarAccountList
    /// the page beside the list, whose row is marked
    let selection: AccountNavigationPath?
    let open: (SidecarAccountRow) -> Void

    var body: some View {
        let hasBeta = betaChannel.showsBeta && subscriptionBalanceViewModel.earlyAccess != nil
        let groups = list.screen?.groups ?? []
        VStack(spacing: 0) {
            ForEach(groups) { group in
                if group.id != groups.first?.id {
                    Spacer().frame(height: KitSpace.xl)
                }
                ForEach(group.rows) { row in
                    // one this build doesn't know has no page to open
                    if let known = SidecarAccountRow(rawValue: row.id) {
                        AccountNavLink(
                            title: known.title,
                            icon: known.icon,
                            action: { open(known) },
                            isSelected: selection != nil && selection == known.page,
                            helpTopic: known == .extenders ? .extender : nil
                        ) {
                            SidecarAccountRowEnd(row: known, value: row.value)
                        }
                        .disabled(!row.isEnabled)
                        .accessibilityIdentifier("acceptance.account." + row.id.replacingOccurrences(of: "_", with: ""))
                    }
                }
            }
        }
        .onAppear {
            isOnScreen = true
            list.setBeta(hasBeta)
            list.setShown(presentationActive, in: viewer)
        }
        .onDisappear {
            isOnScreen = false
            list.setShown(false, in: viewer)
        }
        .onChange(of: presentationActive) { isActive in
            list.setShown(isOnScreen && isActive, in: viewer)
        }
        .onChange(of: hasBeta) { hasBeta in
            list.setBeta(hasBeta)
        }
    }
}

/// What a row says after its name.
private struct SidecarAccountRowEnd: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 12

    let row: SidecarAccountRow
    let value: SidecarAccountListScreen.Value

    var body: some View {
        switch value {
        case .loading:
            Skeleton(width: 88, height: height)
                .skeletonGroup("Loading...")
        case .none:
            if row == .computeBalance {
                // the balance has a controller of its own
                ComputeBalanceRowValue()
            }
        case .projected(let rank):
            words(PointsLeaderboardIndicator.rankText(rank) + " " + ProtocolText.projected)
        case .waiting(let count):
            words(KitRules.facts([String(localized: "Waiting"), count.formatted()]) ?? "")
        case .devices(let count):
            words(count.formatted())
        case .name(let name):
            words(name)
        }
    }

    private func words(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .lineLimit(1)
    }
}
