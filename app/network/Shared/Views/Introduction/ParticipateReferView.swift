//
//  ParticipateRefer.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 9/25/25.
//

import SwiftUI

struct ParticipateReferView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let close: () -> Void
    let back: () -> Void
    let totalReferrals: Int
    let referralCode: String
    let terms: ReferralTerms
    /// the sdk's load state of the code and its counts
    let referralLoad: SectionLoad
    /// the GiB/day the referrals earn, the sdk's
    let referralEarnedGiBPerDay: Int
    var retryReferralCode: (() -> Void)? = nil
    let continueAction: () -> Void
    
    var body: some View {
        
        GeometryReader { proxy in
            
            ScrollView {
                
                VStack(alignment: .leading, spacing: 0) {

                    IntroductionTopBar(step: 4, onSkip: close, onBack: back)

                    Spacer().frame(height: KitSpace.l)
                    
                    Text("Refer friends")
                        .font(themeManager.currentTheme.secondaryTitleFont)
                    
                    Spacer().frame(height: KitSpace.l)
                    
                    Text("When you refer a friend:")
                        .font(themeManager.currentTheme.toolbarTitleFont)
                    
                    Spacer().frame(height: KitSpace.l)
                    
                    IntroBulletPoint(text: "You get +\(terms.bonusGiBPerDay) GiB/day for life")

                    IntroBulletPoint(text: "Your friend gets +\(terms.referredBonusGiBPerDay) GiB/day for life")

                    Spacer().frame(height: KitSpace.xl)

                    // the gold panel carries the referral count bar; there is
                    // no separate progress card above it
                    ReferralGoldPanel(
                        referralCode: referralCode,
                        totalReferrals: totalReferrals,
                        earnedGiBPerDay: referralEarnedGiBPerDay,
                        terms: terms,
                        load: referralLoad,
                        onRetry: retryReferralCode
                    )
                    
                    Spacer(minLength: KitSpace.xl)
                    
                    UrButton(text: "Next", action: continueAction)
                    .accessibilityIdentifier("acceptance.introduction.refer.continue")
                    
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
    ParticipateReferView(
        close: {},
        back: {},
        totalReferrals: 2,
        referralCode: "TZ1TJX",
        terms: ReferralTerms(maxReferrals: 20, bonusGiBPerDay: 3, referredBonusGiBPerDay: 3),
        referralLoad: .loaded,
        referralEarnedGiBPerDay: 6,
        continueAction: {}
    )
    .environmentObject(ThemeManager.shared)
    .environmentObject(IntroConnectorState())
}
