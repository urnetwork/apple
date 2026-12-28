//
//  IntroductionQuickConnectView.swift
//  URnetwork
//
//  The last onboarding page: the Control Center quick connect toggle and the
//  Home Screen widgets with the steps to add them (QuickConnectAndWidgetsView,
//  shared with Account > Widgets), under the onboarding chrome.
//

import SwiftUI

struct IntroductionQuickConnectView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let close: () -> Void
    let back: () -> Void
    /// The compute balance's page over this step, from the bar on the widget.
    let openCompute: () -> Void
    /// Where "Get connected" goes: the offer page, or out of the flow for the holdout.
    var continueAction: (() -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {

                    IntroductionTopBar(step: 5, onSkip: close, onBack: back)

                    Spacer().frame(height: KitSpace.l)

                    Text("Connect in one tap")
                        .font(themeManager.currentTheme.secondaryTitleFont)

                    Spacer().frame(height: KitSpace.l)

                    // sample data: nobody has connected yet at this point
                    QuickConnectAndWidgetsView(data: .sample(), openCompute: openCompute)

                    Spacer(minLength: KitSpace.xl)

                    UrButton(text: "Get connected", action: continueAction ?? close)
                        .accessibilityIdentifier("acceptance.introduction.finish")
                }
                .padding(KitSpace.l)
                .tabletReadableColumn()
                .frame(minHeight: proxy.size.height)
            }
        }
        .navigationBarBackButtonHidden(true)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }
}

#Preview {
    IntroductionQuickConnectView(close: {}, back: {}, openCompute: {})
        .background(Color.urBlack)
        .environmentObject(ThemeManager.shared)
        .environmentObject(IntroConnectorState())
}
