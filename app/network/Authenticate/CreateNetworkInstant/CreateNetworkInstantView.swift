//
//  CreateNetworkInstantView.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

private struct InstantAccountResult: Identifiable {
    let id = UUID()
    let jwt: String
    let seedphrase: String
    let request: NetworkLoginRequest
}

struct CreateNetworkInstantView: View {

    @Environment(\.networkLoginContext) private var loginContext
    @EnvironmentObject var themeManager: ThemeManager

    @StateObject private var viewModel: ViewModel

    let handleSuccess: NetworkLoginHandler
    let back: () -> Void

    @State private var accountResult: InstantAccountResult? = nil
    @State private var completionGate = InstantAccountCompletionGate()

    init(
        urApiService: UrApiServiceProtocol,
        handleSuccess: @escaping NetworkLoginHandler,
        back: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: ViewModel(urApiService: urApiService))
        self.handleSuccess = handleSuccess
        self.back = back
    }

    var body: some View {
        // the sign-in page's tablet treatment: carousel beside the form in
        // landscape, the form column centered in portrait
        AuthTabletLayout {
            VStack(alignment: .center) {

                Text("Create Instant Account")
                    .foregroundColor(.urWhite)
                    .font(themeManager.currentTheme.secondaryTitleFont)

                Spacer().frame(height: KitSpace.l)

                Text("No email, phone, or password needed. Your account is secured by a seedphrase.")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .font(themeManager.currentTheme.bodyFont)
                    .multilineTextAlignment(.center)

                Spacer().frame(height: KitSpace.xxl)

                KitCheckBox(isOn: $viewModel.termsAgreed, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingAccount, takesLabel: false) {
                    Text("I agree to URnetwork's [Terms and Services](https://ur.io/terms) and [Privacy Policy](https://ur.io/privacy)")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                }
                .accessibilityIdentifier("acceptance.instant.terms")

                Spacer().frame(height: KitSpace.l)

                // the marketing opt-out shown at collection: on by default, one tap off
                UrSwitchToggle(isOn: $viewModel.productUpdates, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingAccount) {
                    Text("Periodic product updates")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                }
                .accessibilityIdentifier("acceptance.instant.productUpdates")

                Spacer().frame(height: KitSpace.xl)

                // the optional referral code, always visible above Create
                // Account (the Windows sign-up's bonus code field)
                ReferralCodeFieldView(
                    entry: viewModel.referralEntry,
                    isEnabled: detailsEnabled,
                    accessibilityIdentifier: "acceptance.instant.referral"
                )

                Spacer().frame(height: KitSpace.xl)

                UrButton(
                    text: "Create Account",
                    action: {
                        guard let request = loginContext?.begin() else { return }
                        Task {
                            guard request.isCurrent else { return }
                            let result = await viewModel.createInstantAccount(request: request)
                            guard request.isCurrent else { return }
                            if let (jwt, seedphrase) = result {
                                // it signs in once its own phrase is saved: no
                                // other network's comes over it meanwhile
                                SeedphraseChanges.shared.signedIn(byJwt: jwt)
                                accountResult = InstantAccountResult(jwt: jwt, seedphrase: seedphrase, request: request)
                            }
                        }
                    },
                    enabled: viewModel.formIsValid && !viewModel.isHeld,
                    isProcessing: viewModel.isCreatingAccount,
                    accessibilityIdentifier: "acceptance.instant.create"
                )

                Spacer().frame(height: KitSpace.s)

                StillWorkingText(active: viewModel.isCreatingAccount)

                UrInlineErrorText(message: viewModel.errorMessage)

            }
            .padding(KitSpace.l)
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { back() }) {
                    Image(systemName: "chevron.left")
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            #elseif os(macOS)
            ToolbarItem {
                Button(action: { back() }) {
                    Image(systemName: "chevron.left")
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            #endif
        }
        #if os(iOS)
        .navigationBarBackButtonHidden(true)
        .fullScreenCover(item: $accountResult) { result in
            SeedphraseDisplayView(
                seedphrase: result.seedphrase,
                onConfirmed: { _ in
                    complete(result)
                }
            )
            .environmentObject(themeManager)
        }
        #elseif os(macOS)
        .sheetOffTheFold(item: $accountResult) { result in
            SeedphraseDisplayView(
                seedphrase: result.seedphrase,
                onConfirmed: { _ in
                    complete(result)
                }
            )
            .environmentObject(ThemeManager.sheet)
            // the only sign-in of the new account, shown once
            .sheetHeld(true)
        }
        #endif
    }

    /// The form is the person's: no create runs, and no sign-up without an
    /// answer waits for the same details.
    private var detailsEnabled: Bool {
        !viewModel.isCreatingAccount && !viewModel.detailsHeld
    }

    private func complete(_ result: InstantAccountResult) {
        guard result.request.isCurrent else { return }
        guard let login = completionGate.takeCreatedLogin(jwt: result.jwt) else {
            print("[CreateNetworkInstantView] duplicate seedphrase confirmation suppressed")
            return
        }
        accountResult = nil
        Task {
            await handleSuccess(login, result.request)
        }
    }

}
