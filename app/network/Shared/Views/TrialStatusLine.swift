//
//  TrialStatusLine.swift
//  URnetwork
//
//  The plan cards' line while the network is in a store's free trial (the
//  sdk's TrialStatus, see SubscriptionState): when the trial ends, and what
//  the store charges then per period, or that it won't renew. One line in
//  the words of the sdk's key; a key this app has no words for shows nothing.
//

import SwiftUI

struct TrialStatusLine: View {

    @EnvironmentObject var themeManager: ThemeManager

    let trial: TrialStatus

    var body: some View {
        if let line = SubscriptionStateText.trialLine(trial) {
            Text(line)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.plan.trialStatus")
        }
    }
}
