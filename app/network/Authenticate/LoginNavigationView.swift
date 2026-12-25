//
//  LoginNavigationView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import SwiftUI
import URnetworkSdk

struct LoginNavigationView: View {
    
    @StateObject private var viewModel = ViewModel()
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    var api: SdkApi
    var cancel: (() -> Void)? = nil
    // for the account this device is already in (AccountSignIn): no account
    // is made here
    var signsInAgain = false
    var handleSuccess: NetworkLoginHandler

    let loginOrigin: NetworkLoginOrigin

    // A view hierarchy owns one API. Origin identity recreates it on every
    // accepted space/session change; retained old work still uses its old API.
    private var urApiService: UrApiServiceProtocol { UrApiService(api: api) }

    init(api: SdkApi, loginOrigin: NetworkLoginOrigin, cancel: (() -> Void)? = nil, signsInAgain: Bool = false, handleSuccess: @escaping NetworkLoginHandler) {
        self.api = api
        self.loginOrigin = loginOrigin
        self.cancel = cancel
        self.signsInAgain = signsInAgain
        self.handleSuccess = handleSuccess
    }

    private func navigate(_ path: LoginInitialNavigationPath) {
        if signsInAgain, path.makesAccount {
            // a sign-in that the server knows no account for
            if let message = AccountSignInEnd.otherAccount.message {
                snackbarManager.showSnackbar(message: message)
            }
            return
        }
        viewModel.navigate(path)
    }

    var body: some View {
        NavigationStack(
            path: $viewModel.navigationPath
        ) {
            LoginInitialView(
                urApiService: urApiService,
                navigate: navigate,
                cancel: cancel,
                signsInAgain: signsInAgain,
                handleSuccess: { jwt, request in
                    await handleSuccess(.existing(jwt), request)
                }
            )
            .id(loginOrigin.id)
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            .navigationDestination(for: LoginInitialNavigationPath.self) { path in
                switch path {
                    case .password(let userAuth):
                        LoginPasswordView(
                            userAuth: userAuth,
                            navigate: navigate,
                            handleSuccess: { jwt, request in
                                await handleSuccess(.existing(jwt), request)
                            },
                            api: api
                        )
                        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                    case .createNetwork(let authLoginArgs, let bittensorWalletId, let networkName):
                        CreateNetworkView(
                            authLoginArgs: authLoginArgs,
                            bittensorWalletId: bittensorWalletId,
                            networkName: networkName,
                            navigate: viewModel.navigate,
                            handleSuccess: { jwt, request in
                                await handleSuccess(.created(jwt), request)
                            },
                            api: api,
                            urApiService: urApiService
                        )
                        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                    case .verify(let userAuth, let sendNotice):
                        CreateNetworkVerifyView(
                            userAuth: userAuth,
                            sendNotice: sendNotice,
                            api: api,
                            backToRoot: viewModel.backToRoot,
                            handleSuccess: { jwt, request in
                                await handleSuccess(.created(jwt), request)
                            }
                        )
                        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .resetPassword(let userAuth):
                    ResetPasswordView(
                        userAuth: userAuth,
                        popNavigationStack: viewModel.back,
                        api: api
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .seedphrase:
                    LoginSeedphraseView(
                        urApiService: urApiService,
                        handleSuccess: { jwt, request in
                            await handleSuccess(.existing(jwt), request)
                        },
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .authCode:
                    LoginAuthCodeView(
                        urApiService: urApiService,
                        handleSuccess: { jwt, request in
                            await handleSuccess(.existing(jwt), request)
                        },
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .createInstant:
                    CreateNetworkInstantView(
                        urApiService: urApiService,
                        handleSuccess: handleSuccess,
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                }
            }
        }
        .environment(\.networkLoginContext, NetworkLoginContext(
            manager: deviceManager,
            origin: loginOrigin,
            // a sign-in that can't start says why, such as a sign-out still
            // finishing, instead of leaving the tap without an answer
            refused: { refusal in
                snackbarManager.showSnackbar(message: refusal.message)
            }
        ))
        // why the server signed this app out, when it said (SignedOutNotice):
        // shown once, dismissing it clears it
        .alert(
            deviceManager.signedOutNotice?.message ?? "",
            isPresented: Binding(
                get: { deviceManager.signedOutNotice != nil },
                set: { presented in
                    if !presented {
                        deviceManager.dismissSignedOutNotice()
                    }
                }
            ),
            presenting: deviceManager.signedOutNotice
        ) { _ in
            Button(String(localized: "Got it")) {
                deviceManager.dismissSignedOutNotice()
            }
        }
    }
}

#Preview {
    LoginNavigationView(
        api: SdkApi(),
        loginOrigin: NetworkLoginOrigin(),
        handleSuccess: { _, _ in }
    )
}
