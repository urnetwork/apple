//
//  RedeemBalanceCodeSheet.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 1/9/26.
//

import SwiftUI

struct RedeemBalanceCodeSheet: View {
    
    let closeSheet: () -> Void
    // the code's data, or a gift code's year of Pro, is granted: the caller
    // reads the balance and the plan, and confirms it (BalanceCodeRedeemedView)
    let onSuccess: (RedeemedBalanceCode) -> Void
    @StateObject private var viewModel: ViewModel
    
    @EnvironmentObject var themeManager: ThemeManager
    
    init(
        closeSheet: @escaping () -> Void,
        onSuccess: @escaping (RedeemedBalanceCode) -> Void,
        api: UrApiServiceProtocol
    ) {
        self.closeSheet = closeSheet
        self.onSuccess = onSuccess
        
        _viewModel = StateObject.init(wrappedValue: ViewModel(
            api: api,
        ))
        
    }
    
    var body: some View {
        
        NavigationStack {
        
            VStack {
                
                UrTextField(
                    text: $viewModel.code,
                    label: "Balance code",
                    placeholder: "Enter balance code",
                    supportingText: viewModel.redeemState == .invalid ? "Invalid balance code" : "",
                    isEnabled: viewModel.redeemState != .validating,
                    validationState: viewModel.redeemState,
                    submitLabel: .done,
                    onSubmit: {
                        Task {
                            let result = await viewModel.redeem()
                            self.handleResult(result)
                        }
                    }
                )

                // a code not redeemed now that is not invalid (a discounted
                // gift pack's year on this account, a code already redeemed,
                // or no answer): why, never "invalid"
                if let notRedeemedMessage = viewModel.notRedeemedMessage {
                    Text(notRedeemedMessage)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("acceptance.redeem.refusal")
                }

                /**
                 * Someone opening this sheet with no code needs to know where to get
                 * one. The App Store builds name no place to pay outside the store
                 * (owner, 2026-12-27), so only the direct download says it.
                 */
                if BillingDistribution.current.leadsToOtherBilling {
                    Text("Don't have a code? Data codes can be purchased at ur.io and emailed to you.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, KitSpace.m)
                }

                Spacer()

            }
            .padding(KitSpace.l)
            .toolbar {
                
                ToolbarItem(placement: .primaryAction) {
                    Button(
                        "Redeem",
                        action: {
                            Task {
                                let result = await viewModel.redeem()
                                self.handleResult(result)
                            }
                        },
                        
                    )
                    .disabled(!viewModel.canRedeem)
                }
                
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        closeSheet()
                    }) {
                        Image(systemName: "xmark")
                    }
                }
            }
            .navigationTitle("Redeem Code")
            
        }
        .presentationDetents([.height(272)])
        
    }
    
    private func handleResult(_ result: Result<RedeemedBalanceCode, Error>) {
        print("RedeemBalanceCode handleResult")
        switch result {
            
        case .success(let redeemed):

            onSuccess(redeemed)
            
            break
        case .failure(let error):
            print("CreateNetworkView: handleResult: \(error.localizedDescription)")
            break
            
        }
    }
    
}

//#Preview {
//    RedeemBalanceCodeSheet()
//}
