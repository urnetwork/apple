//
//  CreateNetworkView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import SwiftUI
import URnetworkSdk

struct CreateNetworkView: View {

    var authLoginArgs: SdkAuthLoginArgs
    // the Bittensor wallet that signed the wallet auth (nil: none): a refusal of
    // a signature from another account names it
    var bittensorWalletId: String?
    var navigate: (LoginInitialNavigationPath) -> Void
    
    var userAuth: String?
    var authJwt: String?
    
    var handleSuccess: NetworkLoginCredentialHandler
    
    @Environment(\.networkLoginContext) private var loginContext
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    
    @StateObject private var viewModel: ViewModel

    @FocusState private var focusedField: Field?
    
    /// `networkName` is the name the network name field starts with, the
    /// server's suggestion (a new X account: the X handle); "" starts it
    /// empty. The field stays editable either way.
    init(
        authLoginArgs: SdkAuthLoginArgs,
        bittensorWalletId: String? = nil,
        networkName: String = "",
        navigate: @escaping (LoginInitialNavigationPath) -> Void,
        handleSuccess: @escaping NetworkLoginCredentialHandler,
        api: SdkApi,
        urApiService: UrApiServiceProtocol
    ) {
        
        var authType: AuthType = .password
        
        if authLoginArgs.authJwtType == "apple" {
            authType = AuthType.apple
        }
        
        if authLoginArgs.authJwtType == "google" {
            authType = AuthType.google
        }

        // a Microsoft identity token signs up as Google's does: no password
        if authLoginArgs.authJwtType == SdkAuthJwtTypeMicrosoft {
            authType = AuthType.microsoft
        }

        // and so does the api's identity token for an X account
        if authLoginArgs.authJwtType == SdkAuthJwtTypeX {
            authType = AuthType.x
        }
        
        if authLoginArgs.walletAuth != nil {
            authType = AuthType.solana
        }
        
        _viewModel = StateObject.init(wrappedValue: ViewModel(
            api: api,
            urApiService: urApiService,
            authType: authType,
            userAuth: authLoginArgs.userAuth,
            networkName: networkName
        ))
        
        self.authLoginArgs = authLoginArgs
        self.bittensorWalletId = bittensorWalletId
        
        if !authLoginArgs.userAuth.isEmpty {
            self.userAuth = authLoginArgs.userAuth
        } else {
            self.userAuth = nil
        }
        
        if authLoginArgs.authJwtType == "apple" && !authLoginArgs.authJwt.isEmpty {
            self.authJwt = authLoginArgs.authJwt
        } else {
            self.authJwt = nil
        }
        
        self.navigate = navigate
        self.handleSuccess = handleSuccess
    }

    enum Field {
        case networkName, password
    }
    
    var body: some View {

        GeometryReader { geometry in
            
            ScrollView(.vertical) {
                VStack(alignment: .center) {
                    Text("Join URnetwork", comment: "URnetwork is the project name and should not be translated")
                        .foregroundColor(.urWhite)
                        .font(themeManager.currentTheme.secondaryTitleFont)
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    if let userAuth = userAuth {
                        
                        #if os(iOS)
                        UrTextField(
                            text: .constant(userAuth),
                            label: "Email or phone number",
                            placeholder: "Enter your phone number or email",
                            isEnabled: false,
                            keyboardType: .emailAddress,
                            submitLabel: .next
                        )
                        #elseif os(macOS)
                        UrTextField(
                            text: .constant(userAuth),
                            label: "Email or phone number",
                            placeholder: "Enter your phone number or email",
                            isEnabled: false,
                            submitLabel: .next
                        )
                        #endif
                        
                        Spacer().frame(height: KitSpace.xl)
                        
                    }
                    
                    UrTextField(
                        text: $viewModel.networkName,
                        label: "Network name",
                        placeholder: "Enter a name for your network",
                        supportingText: viewModel.networkNameSupportingText,
                        isEnabled: detailsEnabled,
                        validationState: viewModel.networkNameValidationState,
                        submitLabel: .next,
                        disableCapitalization: true,
                        accessibilityIdentifier: "acceptance.create.network"
                    )
                    .focused($focusedField, equals: .networkName)
                    .onSubmit {
                        
                        if (userAuth != nil) {
                            focusedField = .password
                        }
                        
                    }
                    
                    if (userAuth != nil) {
                        
                        Spacer().frame(height: KitSpace.xl)
                        
                        UrTextField(
                            text: $viewModel.password,
                            label: "Password",
                            placeholder: "************",
                            supportingText: "Password must be at least 12 characters long",
                            isEnabled: !viewModel.isCreatingNetwork && !viewModel.passwordHeld,
                            submitLabel: .done,
                            isSecure: true,
                            accessibilityIdentifier: "acceptance.create.password"
                        )
                        .focused($focusedField, equals: .password)
                        
                    }
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    KitCheckBox(isOn: $viewModel.termsAgreed, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingNetwork, takesLabel: false) {
                        Text("I agree to URnetwork's [Terms and Services](https://ur.io/terms) and [Privacy Policy](https://ur.io/privacy)")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                    }
                    .accessibilityIdentifier("acceptance.create.terms")

                    Spacer().frame(height: KitSpace.l)

                    // the marketing opt-out shown at collection: on by default, one tap off
                    UrSwitchToggle(isOn: $viewModel.productUpdates, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingNetwork) {
                        Text("Periodic product updates")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                    }
                    .accessibilityIdentifier("acceptance.create.productUpdates")
                    
                    Spacer().frame(height: KitSpace.xl)

                    // the optional referral code, always visible above
                    // Continue (the Windows sign-up's bonus code field)
                    ReferralCodeFieldView(
                        entry: viewModel.referralEntry,
                        isEnabled: detailsEnabled,
                        accessibilityIdentifier: "acceptance.create.referral"
                    )
                    
                    Spacer().frame(height: KitSpace.xl)
                    
                    UrButton(
                        text: "Continue",
                        action: {
                            
                            #if canImport(UIKit)
                            hideKeyboard()
                            #endif
                            
                            guard let request = loginContext?.begin() else { return }
                            Task {
                                guard request.isCurrent else { return }
                                let result = await viewModel.createNetwork(
                                    userAuth: userAuth,
                                    authJwt: authLoginArgs.authJwt,
                                    authType: authLoginArgs.authJwtType,
                                    walletAuth: authLoginArgs.walletAuth,
                                    request: request
                                )
                                guard request.isCurrent else { return }
                                await handleResult(result, request: request)
                            }
                            
                        },
                        enabled: viewModel.formIsValid && !viewModel.isCreatingNetwork && !viewModel.isHeld,
                        isProcessing: viewModel.isCreatingNetwork,
                        accessibilityIdentifier: "acceptance.create.submit"
                    )
                    
                    Spacer().frame(height: KitSpace.s)
                    
                    StillWorkingText(active: viewModel.isCreatingNetwork)

                    UrInlineErrorText(message: viewModel.createNetworkErrorMessage)

                    if let userAuth {
                        TeamSignInPart(address: userAuth, isEnabled: !viewModel.isCreatingNetwork)
                    }
                    
                }
                .padding(KitSpace.l)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: 400)
                .frame(maxWidth: .infinity)
            }
        }
    }
    
    /// The form is the person's: no create runs, and no sign-up without an
    /// answer waits for the same details.
    private var detailsEnabled: Bool {
        !viewModel.isCreatingNetwork && !viewModel.detailsHeld
    }

    private func handleResult(_ result: LoginNetworkResult, request: NetworkLoginRequest) async {
        print("CreateNetworkView handleResult")
        switch result {
            
        case .successWithJwt(let jwt):
            await handleSuccess(jwt, request)
            break
        case .successWithVerificationRequired(let sendNotice):
            if let userAuth = userAuth {
                print("CreateNetworkView: navigate to verify")
                navigate(.verify(userAuth, sendNotice: sendNotice))
            } else {
                print("CreateNetworkView: successWithVerificationRequired: userAuth is nil")
            }
            break
        case .failure(let error):
            print("CreateNetworkView: handleResult: \(error.localizedDescription)")
            viewModel.setCreateNetworkErrorMessage(createNetworkFailureMessage(error, bittensorWalletId: bittensorWalletId))
            if case SignUpMayExistError.signsInWithPassword(let userAuth) = error {
                navigate(.password(userAuth))
            }
            break
            
        }
    }
    
}

//#Preview {
//    ZStack {
//        CreateNetworkView(
//            authLoginArgs: SdkAuthLoginArgs(),
//            navigate: {_ in },
//            handleSuccess: {_ in },
//            api: SdkApi()
//        )
//    }
//    .environmentObject(ThemeManager.shared)
//    .background(ThemeManager.shared.currentTheme.backgroundColor)
//}
