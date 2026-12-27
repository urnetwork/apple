//
//  SidecarTabPage.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

/// What the Burner, Bot and Support tabs draw, the same under the bar on iOS
/// and beside the sidebar on macOS. The sdk's shell names the tab's first
/// screen: the area, or the shipped survey.
struct SidecarTabPage: View {
    let tab: SidecarShellScreen.Tab
    let navigators: SidecarNavigators
    let urApiService: UrApiServiceProtocol

    var body: some View {
        switch tab.screenId {
        case SdkSidecarShellScreenBurner:
            BurnerArea(navigator: navigators.burner)
        case SdkSidecarShellScreenBot:
            BotArea(navigator: navigators.bot, kept: navigators.botRun)
        case SdkSidecarShellScreenConversation:
            SupportArea(navigator: navigators.support)
        default:
            FeedbackView(urApiService: urApiService)
        }
    }
}
