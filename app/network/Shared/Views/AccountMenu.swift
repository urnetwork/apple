//
//  AccountActions.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/29.
//

import SwiftUI
import URnetworkSdk

/// Pro gold. Reserved for the Pro entitlement across the product — this ring, the
/// avatar ring on Android, the network-name button on ur.io. Because it is used for
/// nothing else, gold reads as "this account is Pro" rather than as decoration.
private let proGold = Color(red: 1.0, green: 0.77, blue: 0.0)
private let proGoldLight = Color(red: 1.0, green: 0.88, blue: 0.51)

struct AccountMenu: View {

    @EnvironmentObject var themeManager: ThemeManager

    var isGuest: Bool
    var isPro: Bool = false
    var logout: () -> Void
    var networkName: String?
    @Binding var isPresentedCreateAccount: Bool
    
    // opens the one Referrals screen (the Account section's)
    var openReferrals: () -> Void
    
    var body: some View {
    
        Menu {
            
            Button(action: {}) {
                HStack {
                    Text(networkName ?? "Guest")
                    Spacer()
                    Image("ur.symbols.tab.account")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                }
            }

            appearancePicker

            if isGuest {
                Button(action: {
                    isPresentedCreateAccount = true
                }) {
                    Label("Create account", systemImage: "person.crop.circle.badge.plus")
                }
            }
            
            Button(action: {
                logout()
            }) {
                Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .accessibilityIdentifier("acceptance.account.logout")
            
            Button(action: {
                openReferrals()
            }) {
                Label("Refer and earn", systemImage: "heart")
            }
            
        } label: {
            Image("AccountMenuLabelImage")
                .resizable()
                .frame(width: 32, height: 32)
                .clipShape(Circle())
                /**
                 * Pro members get a glowing gold ring around their avatar.
                 *
                 * The ring is an angular gradient so the light appears to travel around
                 * it rather than sitting flat, and the glow is two stacked shadows —
                 * a tight bright one and a wide soft one — which reads as light coming
                 * off the ring rather than a drop shadow under it.
                 */
                .overlay(
                    Group {
                        if isPro {
                            Circle()
                                .strokeBorder(
                                    AngularGradient(
                                        gradient: Gradient(colors: [
                                            proGoldLight, proGold, proGoldLight, proGold, proGoldLight,
                                        ]),
                                        center: .center
                                    ),
                                    lineWidth: 2
                                )
                                .shadow(color: proGold.opacity(0.6), radius: 5)
                                .shadow(color: proGold.opacity(0.3), radius: 11)
                        }
                    }
                )
        }
        .menuStyle(.borderlessButton)
        .accessibilityIdentifier("acceptance.account.menu")
        

    }

    /// The Appearance setting, under the profile (owner, 2026-12-07: "an easy
    /// light mode/dark mode/auto toggle under the profile in the account
    /// screen"): the setting Settings' Appearance shows, ThemeManager's, kept
    /// by the sdk and applied at once. A menu holds no segmented control of
    /// the app's own: from iOS 17 and macOS 14 it is the menu's, a palette,
    /// one row of the three choices with the picked one marked; before them
    /// the choices are inline, the picked one checked.
    @ViewBuilder
    private var appearancePicker: some View {
        let selection = Binding(
            get: { themeManager.appearance },
            set: { themeManager.setAppearance($0) }
        )
        if #available(iOS 17.0, macOS 14.0, *) {
            Picker("Appearance", selection: selection) {
                appearanceChoices
            }
            .pickerStyle(.palette)
            .accessibilityIdentifier("acceptance.account.appearance")
        } else {
            Picker("Appearance", selection: selection) {
                appearanceChoices
            }
            .pickerStyle(.inline)
            .accessibilityIdentifier("acceptance.account.appearance")
        }
    }

    /// Dark, Light and Auto, in Settings' order (and the other apps'), each
    /// named for VoiceOver where the palette shows only its symbol.
    @ViewBuilder
    private var appearanceChoices: some View {
        Label("Dark", systemImage: "moon").tag(AppearanceMode.dark)
        Label("Light", systemImage: "sun.max").tag(AppearanceMode.light)
        Label("Auto", systemImage: "circle.lefthalf.filled").tag(AppearanceMode.auto)
    }
}

//#Preview {
//    AccountMenu(
//        isGuest: false,
//        logout: {},
//        isPresentedCreateAccount: .constant(false),
//        referralLinkViewModel: ReferralLinkViewModel(api: SdkApi())
//    )
//}
