//
//  SidecarTabPage.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

/// What the Burner, Bot and Support tabs draw, the same under the bar on iOS
/// and beside the sidebar on macOS. The sdk's shell names the tab's first
/// screen: the area, the page that explains it to an account that waits for
/// early access, or the shipped survey.
struct SidecarTabPage: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var subscriptionBalanceViewModel: SubscriptionBalanceViewModel

    let tab: SidecarShellScreen.Tab
    let navigators: SidecarNavigators
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    /// the profile's name, "" while it isn't known
    let profileName: String

    var body: some View {
        switch tab.screenId {
        case SdkSidecarShellScreenBurner:
            BurnerArea(navigator: navigators.burner, profileName: profileName)
        case SdkSidecarShellScreenBot:
            BotArea(navigator: navigators.bot, kept: navigators.botRun)
        case SdkSidecarShellScreenConversation:
            SupportArea(navigator: navigators.support)
        case SdkSidecarShellScreenBurnerExplainer, SdkSidecarShellScreenBotExplainer:
            NavigationStack {
                BetaScreen(
                    api: api,
                    device: device,
                    deviceManager: deviceManager,
                    balance: subscriptionBalanceViewModel,
                    urApiService: urApiService,
                    networkName: deviceManager.parsedJwt?.networkName ?? ""
                )
                .id(ObjectIdentifier(device))
                .navigationTitle(tab.id.title)
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            }
        default:
            FeedbackView(urApiService: urApiService)
        }
    }
}
