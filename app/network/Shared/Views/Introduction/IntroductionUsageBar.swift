//
//  IntroductionUsageBar.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 10/1/25.
//

import SwiftUI

struct IntroductionUsageBar: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    
    let close: () -> Void
    let back: () -> Void
    let totalReferrals: Int
    let referralCode: String
    let meanReliabilityWeight: Double
    /// The compute balance's page over this step, which is there again after.
    let openCompute: () -> Void
    let continueAction: () -> Void
    
    var body: some View {
        
        GeometryReader { proxy in
        
            ScrollView {
            
                VStack(alignment: .leading, spacing: 0) {

                    IntroductionTopBar(step: 2, onSkip: close, onBack: back)

                    Spacer().frame(height: KitSpace.l)
                    
                    Text("Your bandwidth")
                        .font(themeManager.currentTheme.secondaryTitleFont)

                    Spacer().frame(height: KitSpace.l)

                    Text("You get free data every day.")
                        .font(themeManager.currentTheme.toolbarTitleFont)
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    UsageBar(
                        availableByteCount: subscriptionBalanceViewModel.availableByteCount,
                        pendingByteCount: subscriptionBalanceViewModel.pendingByteCount,
                        usedByteCount: subscriptionBalanceViewModel.usedBalanceByteCount,
                        meanReliabilityWeight: meanReliabilityWeight,
                        dailyBalanceByteCount: subscriptionBalanceViewModel.startBalanceByteCount,
                        showReferrals: false,
                        figuresLoad: subscriptionBalanceViewModel.balanceFiguresLoad,
                        openCompute: openCompute
                    )

                    if subscriptionBalanceViewModel.startBalanceByteCount > 0 {

                        Spacer().frame(height: KitSpace.xxl)

                        // the free allowance the server grants (pro.yml free.data per
                        // data_period), never a number typed into the app
                        Text("By default, you get \(formatDailyAllowance(subscriptionBalanceViewModel.startBalanceByteCount)) every day.")
                            .font(themeManager.currentTheme.bodyFont)
                    }
                    
                    Spacer(minLength: KitSpace.xl)
                    
                    VStack {
                     
                        Button(action: continueAction) {
                            Text("Next")
                                .font(themeManager.currentTheme.toolbarTitleFont)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(KitSpace.l)
                                .background(.urElectricBlue)
                                .cornerRadius(KitRadius.small)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("acceptance.introduction.usage.continue")
                        
                    }
                    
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

/// The daily allowance for prose: whole gibibytes without decimals ("30 GiB"), anything else in the balance form.
func formatDailyAllowance(_ byteCount: Int) -> String {
    let gib = 1024 * 1024 * 1024
    if byteCount > 0 && byteCount % gib == 0 {
        return "\(byteCount / gib) GiB"
    }
    return formatBalanceBytes(byteCount)
}

#Preview {
    IntroductionUsageBar(
        close: {},
        back: {},
        totalReferrals: 4,
        referralCode: "ABC123",
        meanReliabilityWeight: 0.2,
        openCompute: {},
        continueAction: {}
    )
    .environmentObject(ThemeManager.shared)
    .environmentObject(SidecarShell())
    .environmentObject(IntroConnectorState())
}
