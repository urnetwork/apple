//
//  AccountTeamIdentity.swift
//  URnetwork
//
//  Whose account it is, in Account's card, and the Team it is in with the
//  person's role there (DESIGN-UI A3). Nothing of a Team in a network of the
//  person's own, or while it isn't known which it is.
//

import SwiftUI
import URnetworkSdk

/// The account the plan is on.
struct AccountPlanName: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let name: String

    var body: some View {
        Text("Account: \(name)")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}

struct AccountTeamIdentity: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let planAccountName: String

    var body: some View {
        SidecarScreen(isPart: true, open: TeamController.init) { screen, _ in
            // the first line is always there: a page without a view never
            // appears, and its controller would not start
            VStack(alignment: .leading, spacing: KitSpace.m) {
                AccountPlanName(name: planAccountName)
                if let screen, isTeam(screen) {
                    team(screen)
                }
            }
        }
    }

    private func team(_ screen: TeamScreen) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: sidecarText("account_team"))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            if !screen.networkName.isEmpty, screen.networkName != planAccountName {
                Text(verbatim: screen.networkName)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
            Text(verbatim: TeamWords.role(screen.roleId))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
        .accessibilityElement(children: .combine)
        .privacySensitive()
    }

    private func isTeam(_ screen: TeamScreen) -> Bool {
        screen.accountId == SdkSidecarTeamAccountMember || screen.accountId == SdkSidecarTeamAccountStanding
    }
}
