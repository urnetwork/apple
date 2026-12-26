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
    @ObservedObject private var teamSignIn = TeamSignIn.shared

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

    /// A sign-in that the person made on these pages. Where a Team's provider
    /// asked for it, the two are linked first, and it is the Team's from then
    /// on (TeamSignIn).
    private func signedIn(_ login: NetworkLogin, _ request: NetworkLoginRequest) async {
        guard let login = await teamSignIn.signedIn(login, asked: request.teamLink) else { return }
        await handleSuccess(login, request)
    }

    /// The person's Team signed them in.
    private func signInWithTeam(_ context: NetworkLoginContext) {
        // one window has it. Where a sign-in can't start, the context says
        // why, and the person starts again
        guard let login = teamSignIn.takeLogin(), let request = context.begin() else { return }
        Task { await handleSuccess(login, request) }
    }

    /// A Team that takes its own provider's sign-in alone refused the person's.
    /// The refusal gives an Owner the way to repair that provider, once.
    private func failed(_ error: Error) {
        if error is TeamSignInRequiredError, api.getTeamRepair() != nil {
            viewModel.set(.teamRepair, isShown: true)
        }
    }

    private var loginContext: NetworkLoginContext {
        NetworkLoginContext(
            manager: deviceManager,
            origin: loginOrigin,
            teamLink: { teamSignIn.ask },
            failed: failed,
            // a sign-in that can't start says why, such as a sign-out still
            // finishing, instead of leaving the tap without an answer
            refused: { refusal in
                snackbarManager.showSnackbar(message: refusal.message)
            }
        )
    }

    var body: some View {
        let loginContext = loginContext
        NavigationStack(
            path: $viewModel.navigationPath
        ) {
            LoginInitialView(
                urApiService: urApiService,
                navigate: navigate,
                cancel: cancel,
                signsInAgain: signsInAgain,
                lookUpTeam: { address in
                    teamSignIn.follow(api, server: deviceManager.activeApiUrl)
                    teamSignIn.look(address)
                },
                handleSuccess: { jwt, request in
                    await signedIn(.existing(jwt), request)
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
                                await signedIn(.existing(jwt), request)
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
                                await signedIn(.created(jwt), request)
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
                                await signedIn(.created(jwt), request)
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
                            await signedIn(.existing(jwt), request)
                        },
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .authCode:
                    LoginAuthCodeView(
                        urApiService: urApiService,
                        handleSuccess: { jwt, request in
                            // the code was made elsewhere, and can be somebody
                            // else's: it is never linked to a work account
                            teamSignIn.end()
                            await handleSuccess(.existing(jwt), request)
                        },
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .createInstant:
                    CreateNetworkInstantView(
                        urApiService: urApiService,
                        handleSuccess: signedIn,
                        back: viewModel.back
                    )
                    .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                case .teamNotice:
                    TeamSignInNoticePage()
                case .teamRepair:
                    TeamRepairPage(api: api, back: viewModel.backToRoot)
                }
            }
        }
        .environment(\.networkLoginContext, loginContext)
        .onAppear {
            teamSignIn.follow(api, server: deviceManager.activeApiUrl)
            if teamSignIn.holdsLogin {
                signInWithTeam(loginContext)
            }
            viewModel.set(.teamNotice, isShown: teamSignIn.notice != nil)
        }
        .onDisappear {
            // the sheet over a signed-in app. The other pages go with the
            // sign-in, or come back in another window
            if cancel != nil {
                teamSignIn.end()
            }
        }
        .kitOnChange(of: teamSignIn.holdsLogin) { holdsLogin in
            if holdsLogin {
                signInWithTeam(loginContext)
            }
        }
        .kitOnChange(of: teamSignIn.screen.asksForAccount) { asksForAccount in
            if asksForAccount {
                // the question stands over every way to sign in
                viewModel.backToRoot()
            }
        }
        .kitOnChange(of: teamSignIn.notice != nil) { viewModel.set(.teamNotice, isShown: $0) }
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
