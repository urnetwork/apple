//
//  BurnerLinkSheet.swift
//  URnetwork
//
//  A link someone else wrote, whole, before it opens: nothing in a message
//  opens at one tap.
//

import SwiftUI

struct BurnerLinkSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    let link: BurnerLink

    var body: some View {
        KitSheet(heading: sidecarText("burner_link_title")) {
            KitSection {
                if !link.host.isEmpty {
                    Text(verbatim: burnerAddress(link.host))
                        .font(themeManager.currentTheme.kitBodyFont)
                        .fontWeight(KitType.strong)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .padding(.bottom, KitSpace.s)
                }
                if !link.otherHost.isEmpty {
                    BurnerLine(
                        text: sidecarText("burner_link_other", burnerAddress(link.otherHost), burnerAddress(link.host)),
                        tone: .danger
                    )
                    .padding(.bottom, KitSpace.s)
                }
                KitCode(text: link.url)
                KitNote(text: sidecarText("burner_link_line"))
                    .padding(.top, KitSpace.gap(.tight))
                KitButton(action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(link.url) }, weight: .text)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel")) { dismiss() },
                primary: KitAction(
                    label: sidecarText("burner_link_open"),
                    isEnabled: URL(string: link.url) != nil
                ) {
                    dismiss()
                    if let url = URL(string: link.url) {
                        openURL(url)
                    }
                }
            )
        }
    }
}
