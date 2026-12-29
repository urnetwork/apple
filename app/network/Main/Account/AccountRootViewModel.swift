//
//  AccountViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/13.
//

import Foundation
import URnetworkSdk

extension AccountRootView {
    
    class ViewModel: ObservableObject {
        // var api: SdkBringYourApi
        
        @Published var isPresentedUpgradeSheet: Bool = false
        /// Where the upgrade sheet was opened from, for its paywall.shown; nil
        /// when it opens on something other than the plans (a paid invoice's
        /// success, an invoice in progress).
        @Published var upgradeSheetEntry: PaywallEntry? = .other
        /// The change of a monthly card plan to yearly (the direct download).
        @Published var isPresentedChangeToYearly: Bool = false
        @Published var isPresentedCreateAccount: Bool = false
        @Published var isPresentedRedeemBalanceCodeSheet: Bool = false
        @Published var balanceCodeRedeemed: Bool = false
        @Published var redeemedBalanceCode = RedeemedBalanceCode(addedByteCount: 0)
        
        /// Opens the upgrade sheet from `entry` (nil: no paywall impression).
        func presentUpgradeSheet(_ entry: PaywallEntry?) {
            upgradeSheetEntry = entry
            isPresentedUpgradeSheet = true
        }

//        init(api: SdkBringYourApi) {
//            self.api = api
//        }
    }
    
}

