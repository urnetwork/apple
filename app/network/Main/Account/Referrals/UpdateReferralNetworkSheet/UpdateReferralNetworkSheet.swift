//
//  UpdateReferralNetworkSheet.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 6/12/25.
//

import SwiftUI
import URnetworkSdk

/**
 * Links a referral network by its code, or unlinks the one linked. The
 * referral network, its state and the changes are the sdk's
 * (ReferralCodeViewController, through ReferralLinkViewModel): Update waits
 * for a complete code (SdkReferralCodeComplete) and both actions wait while a
 * change is out.
 */
struct UpdateReferralNetworkSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject var referralLinkViewModel: ReferralLinkViewModel
    @StateObject private var viewModel = ViewModel()

    var onSuccess: () -> Void
    var dismiss: () -> Void

    init(
        referralLinkViewModel: ReferralLinkViewModel,
        onSuccess: @escaping () -> Void,
        dismiss: @escaping () -> Void
    ) {
        self.referralLinkViewModel = referralLinkViewModel
        self.onSuccess = onSuccess
        self.dismiss = dismiss
    }

    // flips to true when the referral network is linked; shows the gold royal
    // welcome for a beat before handing back to the settings screen
    @State private var showRoyalWelcome = false

    var body: some View {

        if showRoyalWelcome {
            VStack {
                Spacer().frame(height: KitSpace.xl)

                RoyalWelcomeContent(
                    referredBonusGiBPerDay: referralLinkViewModel.terms.referredBonusGiBPerDay,
                    bonusGiBPerDay: referralLinkViewModel.terms.bonusGiBPerDay
                )

                Spacer()
            }
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.xl)
            .task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                onSuccess()
            }
        } else {
            sheetContent
        }
    }

    private var sheetContent: some View {
        VStack {

            Spacer().frame(height: KitSpace.xl)

            HStack {
                Text("Update referral network")
                    .font(themeManager.currentTheme.toolbarTitleFont)

                Spacer()

                #if os(macOS)
                    Button(action: {
                        dismiss()
                    }) {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                #endif

            }

            Spacer().frame(height: KitSpace.s)

            HStack {
                UrTextField(
                    text: $viewModel.referralCode,
                    label: "Enter network referral code",
                    placeholder: "",
                    supportingText: viewModel.codeInputSupportingText

                )
                .keepsSheetDraft($viewModel.referralCode, as: SheetDraftName.referralCode)

                Button(
                    "Update",
                    action: {
                        viewModel.updateReferralNetwork(referralLinkViewModel) {
                            #if os(macOS)
                            SheetDrafts.shared.clear(SheetDraftName.referralCode)
                            #endif
                            // linking a referral network is the royal
                            // welcome moment
                            withAnimation {
                                showRoyalWelcome = true
                            }
                        }
                    },
                )
                .disabled(!SdkReferralCodeComplete(viewModel.referralCode) || referralLinkViewModel.referralNetworkUpdating)
            }

            if case .linked(let referralNetworkName) = referralLinkViewModel.referralNetwork {

                Spacer().frame(height: KitSpace.l)

                HStack {
                    Text("Unlink referral network")
                        .font(themeManager.currentTheme.toolbarTitleFont)

                    Spacer()
                }

                Spacer().frame(height: KitSpace.s)

                HStack(alignment: .bottom) {

                    VStack {
                        HStack {
                            UrLabel(text: "Current referral network")
                            Spacer()
                        }

                        HStack {
                            Text(referralNetworkName)
                                .font(themeManager.currentTheme.bodyFont)
                            Spacer()
                        }
                    }

                    HStack {
                        Spacer()
                        Button(
                            "Unlink",
                            role: .destructive
                        ) {
                            viewModel.unlinkAlertVisible = true
                        }
                        .disabled(referralLinkViewModel.referralNetworkUpdating)
                        .alert(
                            "Unlink referral network",
                            isPresented: $viewModel.unlinkAlertVisible,
                            actions: {
                                Button(role: .destructive) {

                                    viewModel.unlinkReferralNetwork(referralLinkViewModel) {
                                        viewModel.unlinkAlertVisible = false
                                        onSuccess()
                                    }

                                } label: {
                                    Text("Unlink")
                                }

                                Button("Cancel", role: .cancel) {
                                    viewModel.unlinkAlertVisible = false
                                }
                            },
                            message: {
                                Text(
                                    "When unlinking your referral network, you will no longer be able to earn points from \(referralNetworkName)."
                                )
                            }
                        )
                    }

                }

            }

            Spacer()

        }
        .padding(.horizontal, KitSpace.m)
        .padding(.vertical, KitSpace.xl)
        .onAppear {
            // the referral network as it is now, for the unlink row
            referralLinkViewModel.refreshReferralNetwork()
        }
    }
}

//#Preview {
//    UpdateReferralNetworkSheet()
//}
