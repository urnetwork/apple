//
//  LoginInitialView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/20.
//

import SwiftUI
import URnetworkSdk
import AuthenticationServices
import GoogleSignIn

struct LoginInitialView: View {
    
    @Environment(\.networkLoginContext) private var loginContext
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    #if os(macOS) && DIRECT_DOWNLOAD
    // the Google, Apple, Microsoft or X browser sign-in return
    // (urnetwork://oauth/<provider>) NetworkApp.onOpenURL routes here
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    #endif
    @Environment(\.isRegularWidth) private var isRegularWidth
    @StateObject private var viewModel: ViewModel
    // the single sign-on buttons, which follow the server while the page shows
    @StateObject private var ssoMethods = SsoSignInMethodsModel()
    // above the layout switch, so turning or resizing the window never
    // closes the sheet
    @State private var presentNetworkServerSheet = false
    // the page's size without the software keyboard (readsLayoutSize), which
    // picks the layout; nil until measured
    @State private var layoutSize: CGSize? = nil
    #if os(iOS)
    // Google sign-in presents in this view's own window
    @State private var hostingWindow = HostingWindow()
    #endif
    @State private var browserRequest: NetworkLoginRequest?
    @State private var solanaRequest: NetworkLoginRequest?
    @State private var solanaAttempt: NetworkLoginWalletAttempt?
    @State private var bittensorRequest: NetworkLoginRequest?
    // the Solana tile without a wallet app to hand off to (iOS only)
    @State private var presentNoSolanaWalletAlert: Bool = false
    
    let navigate: (LoginInitialNavigationPath) -> Void
    let cancel: (() -> Void)?
    // for the account this device is already in: no account is made here, and
    // the network api stays (LoginNavigationView)
    let signsInAgain: Bool
    // the address was entered: whether its Team has a sign-in of its own is
    // looked up beside the next step (TeamSignIn)
    let lookUpTeam: (String) -> Void
    let handleSuccess: NetworkLoginCredentialHandler
    let urApiService: UrApiServiceProtocol
    @ObservedObject private var teamSignIn = TeamSignIn.shared
    
    init(
        urApiService: UrApiServiceProtocol,
        navigate: @escaping (LoginInitialNavigationPath) -> Void,
        cancel: (() -> Void)? = nil,
        signsInAgain: Bool = false,
        lookUpTeam: @escaping (String) -> Void,
        handleSuccess: @escaping NetworkLoginCredentialHandler
    ) {
        _viewModel = StateObject(wrappedValue: ViewModel(urApiService: urApiService))
        self.lookUpTeam = lookUpTeam
        self.navigate = navigate
        self.cancel = cancel
        self.signsInAgain = signsInAgain
        self.handleSuccess = handleSuccess
        self.urApiService = urApiService
    }
    
    var body: some View {
        
        let deviceExists = deviceManager.device != nil
        let linksTeam = teamSignIn.screen.asksForAccount
        
        GeometryReader { geometry in

            // the carousel beside the form in a regular-width window wider
            // than tall: the window's shape, not the device's orientation, and
            // the whole page, not the part above the software keyboard
            let besideCarousel = TabletLayout.showsCarouselBesideForm(
                isRegularWidth: isRegularWidth,
                layoutSize: layoutSize,
                visibleSize: geometry.size
            )
            // beside the carousel, the form takes the right half of the page;
            // stacked, the column fills the page inside the default padding
            let formWidth: CGFloat? = besideCarousel ? geometry.size.width / 2 : nil
            let stackedMaxSize: CGFloat? = besideCarousel ? nil : CGFloat.infinity
            let stackedPadding: CGFloat? = besideCarousel ? 0 : nil

            ScrollView {

                // One form, in one place in the view tree whichever way the
                // page is laid out: only the carousel moves, beside the form
                // or above it. Two forms, one per layout, lost the email
                // field's focus, and so the keyboard, whenever the layout
                // changed under it.
                HStack(alignment: .center) {

                    if besideCarousel {
                        LoginCarousel()
                            .frame(width: geometry.size.width / 2)
                    }

                    VStack {

                        if linksTeam {
                            TeamLinkHead()
                                .frame(maxWidth: 400)
                        } else if !besideCarousel {
                            LoginCarousel()

                            Spacer().frame(height: KitSpace.xxl)
                        }

                        LoginInitialFormView(
                            userAuth: $viewModel.userAuth,
                            handleUserAuth: handleUserAuth,
                            ssoRows: ssoMethods.rows,
                            explainSsoOff: { provider in
                                viewModel.setLoginErrorMessage(provider.signInOffText)
                            },
                            beginAppleLogin: beginAppleLogin,
                            handleAppleLoginResult: completeAppleLogin,
                            handleGoogleSignInButton: handleGoogleSignInButton,
                            handleBrowserSignIn: handleBrowserSignIn,
                            handleApiBrowserSignIn: handleApiBrowserSignIn,
                            canContinue: viewModel.canContinue,
                            activeLoginAction: viewModel.activeLoginAction,
                            isLoginActionInFlight: viewModel.isLoginActionInFlight,
                            loginErrorMessage: viewModel.loginErrorMessage,
                            deviceExists: deviceExists,
                            presentSignInWithSolanaSheet: {
                                startSolanaSignIn()
                            },
                            signInWithBittensor: {
                                handleBittensorSignIn()
                            },
                            // a code is made elsewhere, and is linked to nothing
                            presentAuthCodeLogin: linksTeam ? nil : {
                                navigate(.authCode)
                            },
                            presentSeedphraseLogin: {
                                navigate(.seedphrase)
                            },
                            presentCreateInstant: signsInAgain ? nil : {
                                navigate(.createInstant)
                            },
                            presentNetworkServer: signsInAgain ? nil : {
                                presentNetworkServerSheet = true
                            }
                        )
                        .frame(width: formWidth, alignment: .leading)

                        // not in the pages that sign in again beside an
                        // account that is signed in
                        if !signsInAgain {
                            LeftDataErase()
                                .frame(width: formWidth)
                        }

                    }
                    .frame(maxWidth: stackedMaxSize, maxHeight: stackedMaxSize)
                    .padding(.all, stackedPadding)

                }
                // fill the height and center the content; a short window scrolls
                .frame(width: geometry.size.width)
                .frame(minHeight: geometry.size.height)

            }
            .modifier(LoginErrorInView(message: viewModel.loginErrorMessage))
            .alert(String(localized: "No Solana Wallets Found"), isPresented: $presentNoSolanaWalletAlert) {
                Button(String(localized: "Got it")) {}
            } message: {
                // the sdk's no_wallet failure: no wallet app to hand off to
                Text(SolanaWalletFailure.app(SdkSolanaWalletFailureNoWallet, provider: nil).message)
            }
            .sheetOffTheFold(isPresented: $viewModel.presentSigninWithSolanaSheet) {
                
                SolanaSignMessageSheet(
                    isSigningMessage: viewModel.isSigningMessage,
                    setIsSigningMessage: viewModel.setIsSigningMessage,
                    signButtonText: "Sign in with Solana",
                    signButtonLabelText: "Sign in",
                    message: viewModel.solanaChallengeMessage ?? "",
                    dismiss: closeSolanaSignIn,
                    beginSigning: {
                        guard let request = solanaRequest, request.isCurrent,
                              let message = viewModel.solanaChallengeMessage else { return nil }
                        let attempt = NetworkLoginWalletAttempt(request: request, message: message)
                        solanaAttempt = attempt
                        return attempt.id
                    },
                    onFailure: failSolanaSignIn
                )
                .onSheetClose(closeSolanaSignIn)
                .environmentObject(ThemeManager.sheet)
                .environmentObject(connectWalletProviderViewModel)
                #if os(iOS)
                .presentationDetents([.height(216)])
                #endif
                
            }
            .sheetOffTheFold(isPresented: Binding(
                get: { viewModel.bittensorConnector.isActive },
                set: { presented in
                    if !presented {
                        cancelBittensorSignIn()
                    }
                }
            )) {
                BittensorWalletSignView(
                    connector: viewModel.bittensorConnector,
                    onChoose: { walletId in
                        guard let request = bittensorRequest, request.isCurrent else { return }
                        Task {
                            guard request.isCurrent else { return }
                            await viewModel.bittensorConnector.choose(
                                walletId: walletId,
                                purpose: SdkBittensorWalletPurposeLogin,
                                isCurrent: { request.isCurrent }
                            )
                        }
                    },
                    onCancel: {
                        cancelBittensorSignIn()
                    }
                )
                .padding(KitSpace.l)
                .background(themeManager.currentTheme.backgroundColor)
                .environmentObject(ThemeManager.sheet)
            }
            .scrollIndicators(.hidden)
            .kitOnChange(of: teamSignIn.isLinking) { isLinking in
                // the wallet signed. What comes of the link is under its sheet
                if isLinking {
                    viewModel.setPresentSigninWithSolanaSheet(false)
                    viewModel.setIsSigningMessage(false)
                }
            }
            .toolbar {
                if let cancel = cancel {
                    
                    #if os(iOS)
                    ToolbarItem(placement: .navigationBarLeading) {
                        
                        Button(action: { cancel() }) {
                            Image(systemName: "xmark")
                        }
                        
                    }
                    #elseif os(macOS)
                    ToolbarItem {
                        
                        Button(action: { cancel() }) {
                            Image(systemName: "xmark")
                        }
                        
                    }
                    #endif
                    
                    ToolbarItem(placement: .principal) {
                        Text(signsInAgain ? "Sign in" : "Create Account")
                            .font(themeManager.currentTheme.toolbarTitleFont)
                    }
                }
            }
        }
        // the page's shape for the layout, measured as if the keyboard were
        // hidden, so typing never changes the layout
        .readsLayoutSize($layoutSize)
        .onAppear {
            ssoMethods.show(networkSpace: deviceManager.networkSpace)
        }
        // Change Network API: the other server's buttons
        .onReceive(deviceManager.$networkSpace) { networkSpace in
            ssoMethods.show(networkSpace: networkSpace)
        }
        .onDisappear {
            ssoMethods.close()
        }
        .sheetOffTheFold(isPresented: $presentNetworkServerSheet) {
            NetworkServerSheet(
                initialHostName: deviceManager.activeHostName,
                currentApiUrl: deviceManager.activeApiUrl,
                currentConnectUrl: deviceManager.activePlatformUrl,
                configuredApiUrl: deviceManager.configuredApiUrl,
                configuredConnectUrl: deviceManager.configuredPlatformUrl,
                managerAvailable: deviceManager.networkSpaceManager != nil,
                onApply: { hostName, apiUrl, connectUrl in
                    deviceManager.applyNetworkSpace(hostName: hostName, apiUrl: apiUrl, connectUrl: connectUrl)
                },
                dismiss: {
                    presentNetworkServerSheet = false
                }
            )
            .environmentObject(ThemeManager.sheet)
            // the sheet's VLESS row edits the active network space
            .environmentObject(deviceManager)
            #if os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 480)
            #endif
        }
        #if os(iOS)
        .readsHostingWindow(hostingWindow)
        #endif
        .onOpenURL { url in
            // NetworkApp took it (TeamSignIn)
            guard !SdkIsTeamSignInReturnUrl(url.absoluteString) else { return }
            // a Bittensor bridge hand-back goes to the SDK session
            if let delivery = viewModel.bittensorConnector.captureBridgeReturn(url) {
                Task { await delivery() }
                return
            }
            let attempt = solanaAttempt
            let isSignatureReturn = ["phantom-sign-message", "solflare-sign-message"].contains(url.host ?? "")
            if isSignatureReturn && attempt?.owns(url) != true { return }
            connectWalletProviderViewModel.handleDeepLink(
                url,
                onSignature: { signature in
                    guard let attempt else { return }
                    let key = connectWalletProviderViewModel.connectedPublicKey ?? ""
                    if !attempt.receive(url, signature: signature, publicKey: key, handle: handleSolanaWalletResult) {
                        // not a signature over the challenge by the connected
                        // key: the wallet's hand-back could not be read
                        let failure = SolanaWalletFailure.app(SdkSolanaWalletFailureWallet, provider: connectWalletProviderViewModel.connectedWalletProvider)
                        attempt.fail(url) {
                            viewModel.failSolanaAttempt(failure, request: attempt.request)
                        }
                    }
                },
                onError: { failure in
                    // the connect step's failure has no attempt yet
                    guard isSignatureReturn else {
                        failSolanaSignIn(failure)
                        return
                    }
                    guard let attempt else { return }
                    attempt.fail(url) {
                        viewModel.failSolanaAttempt(failure, request: attempt.request)
                    }
                }
            )
        }
        #if os(macOS) && DIRECT_DOWNLOAD
        // the api's oauth callback handing a Google or Apple browser sign-in
        // back: only the attempt this screen started is accepted
        .onReceive(deepLinkRouter.$pendingBrowserSso) { ssoReturn in
            guard ssoReturn != nil, let ssoReturn = deepLinkRouter.consumeBrowserSso() else { return }
            handleBrowserSsoReturn(ssoReturn)
        }
        // the api's callback handing a Microsoft or X browser sign-in back,
        // taken only while this screen's attempt waits for it
        .onReceive(deepLinkRouter.$pendingApiBrowserSignIn) { returnUrl in
            guard returnUrl != nil, viewModel.apiBrowserSignInAttempts.isPending,
                  let returnUrl = deepLinkRouter.consumeApiBrowserSignIn() else { return }
            handleApiBrowserSignInReturn(returnUrl)
        }
        #endif
        
    }
    
    /// The Solana tile's tap: the sign-in sheet when a wallet app can take the
    /// hand-off, otherwise the no-wallet alert (iOS probes Phantom and Solflare;
    /// macOS always has the bridge).
    private func startSolanaSignIn() {
        #if os(iOS)
        let walletInstalled = connectWalletProviderViewModel.isWalletAppInstalled(.phantom)
            || connectWalletProviderViewModel.isWalletAppInstalled(.solflare)
        if !walletInstalled {
            presentNoSolanaWalletAlert = true
            return
        }
        #endif
        guard let request = loginContext?.begin() else { return }
        solanaRequest = request
        solanaAttempt = nil
        viewModel.setIsSigningMessage(false)
        Task {
            guard request.isCurrent else { return }
            let ok = await viewModel.prepareSolanaChallenge(request: request)
            guard request.isCurrent else { return }
            if ok {
                viewModel.setPresentSigninWithSolanaSheet(true)
            }
        }
    }

    /// A Solana wallet failure outside a sign attempt's own hand-back: the
    /// wallet would not open, or the connect step failed. Only while the sheet
    /// waits on the wallet; the attempt ends on the failure's message.
    private func failSolanaSignIn(_ failure: SolanaWalletFailure) {
        guard let request = solanaRequest, request.isCurrent, viewModel.presentSigninWithSolanaSheet else { return }
        solanaAttempt = nil
        viewModel.failSolanaAttempt(failure, request: request)
    }

    private func handleSolanaWalletResult(message: String, signature: String, publicKey: String, request: NetworkLoginRequest) async {
        guard request.isCurrent else { return }
        print("handleSolanaWalletResult")

        if viewModel.isSigningForCreateNetwork {
            viewModel.isSigningForCreateNetwork = false
            viewModel.setIsSigningMessage(false)
            viewModel.presentSigninWithSolanaSheet = false

            let createArgsResult = viewModel.createSolanaAuthLoginArgs(message: message, signature: signature, publicKey: publicKey)
            switch createArgsResult {
            case .success(let args):
                navigate(.createNetwork(args))
            case .failure(let error):
                print("error create args result: \(error.localizedDescription)")
                viewModel.setLoginErrorMessage("There was an error logging in")
            }
            return
        }

        guard viewModel.beginLoginAction(.solana) else {
            return
        }

        defer {
            if request.isCurrent { viewModel.endLoginAction(.solana) }
        }

        let createArgsResult = viewModel.createSolanaAuthLoginArgs(message: message, signature: signature, publicKey: publicKey)
        switch createArgsResult {
        case .success(let args):

            let result = await viewModel.authLogin(args: args, request: request)
            await self.handleAuthLoginResult(result, request: request, failureMessage: walletSignInUnconfirmedText(result))
            guard request.isCurrent else { return }
            viewModel.presentSigninWithSolanaSheet = false
            viewModel.setIsSigningMessage(false)

        case .failure(let error):
            print("error create args result: \(error.localizedDescription)")
            viewModel.setIsSigningMessage(false)
            viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
        }
    }
    
    private func beginAppleLogin() -> NetworkLoginRequest? {
        guard !viewModel.isLoginActionInFlight, let request = loginContext?.begin(),
              viewModel.beginLoginAction(.apple) else { return nil }
        return request
    }

    private func completeAppleLogin(_ result: Result<ASAuthorization, any Error>, request: NetworkLoginRequest) async {
        defer {
            if request.isCurrent { viewModel.endLoginAction(.apple) }
        }

        let createArgsResult = viewModel.createAppleAuthLoginArgs(result)
        switch createArgsResult {
        case .success(let args):
            let result = await viewModel.authLogin(args: args, request: request)
            await self.handleAuthLoginResult(result, request: request)
        
        case .failure(let error):
            print("error create args result: \(error.localizedDescription)")
            viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
        }
        
     }
    
    
    private func handleUserAuth() async {
        guard !viewModel.isLoginActionInFlight, let request = loginContext?.begin() else { return }
        let createArgsResult = viewModel.getStarted()
        switch createArgsResult {
        case .success(let args):
            
            guard viewModel.beginLoginAction(.userAuth) else {
                return
            }
            lookUpTeam(viewModel.userAuth)
            
            defer {
                if request.isCurrent { viewModel.endLoginAction(.userAuth) }
            }
            
            let result = await viewModel.authLogin(args: args, request: request)
            await self.handleAuthLoginResult(result, request: request)
        
        case .failure(let error):
            print("error create args result: \(error.localizedDescription)")
            if viewModel.continueShowsPhoneFormat {
                // a phone number the login does not send: say how to write it
                // (apple#193)
                viewModel.setLoginErrorMessage(String(localized: "Check the phone number format. Use the country code and digits only, as in +15551234567."))
            } else {
                viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
            }
        }
        
    }
    
    private func handleGoogleSignInButton() async {
        guard !viewModel.isLoginActionInFlight, let request = loginContext?.begin() else { return }
        guard viewModel.beginLoginAction(.google) else {
            return
        }
        
        defer {
            if request.isCurrent { viewModel.endLoginAction(.google) }
        }
        
        do {
            // Google signs the nonce into the token: the server then takes the token
            // once, and only with the secret that the sdk made the nonce from and
            // sends along
            let nonce = SdkNewGoogleSignInNonce()
            #if os(iOS)
            
            guard let rootViewController = hostingWindow.presenter else {
                print("no root view controller found")
                viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
                return
            }
            
            let signInResult = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: rootViewController, hint: nil, additionalScopes: nil, nonce: nonce
            )
            #elseif os(macOS)
            
            guard let presentingWindow = NSApplication.shared.windows.first else {
              print("There is no presenting window!")
              viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
              return
            }
            
            let signInResult = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presentingWindow, hint: nil, additionalScopes: nil, nonce: nonce
            )
            #endif
            
            guard request.isCurrent else { return }
            let createArgsResult = viewModel.createGoogleAuthLoginArgs(signInResult)
            switch createArgsResult {
            case .success(let args):
                let result = await viewModel.authLogin(args: args, request: request)
                await self.handleAuthLoginResult(result, request: request)
            
            case .failure(let error):
                print("error create args result: \(error.localizedDescription)")
                viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
            }
            
         } catch {
             guard request.isCurrent else { return }
             print("Error signing in: \(error.localizedDescription)")
             // the sdk reads the GoogleSignIn error: the code goes to the log the
             // feedback upload carries and into the message, and a cancel of the
             // sign-in sheet shows nothing
             let nsError = error as NSError
             SdkLogGoogleSignInFailure(SdkGoogleSignInFailureSourceApple, nsError.domain, nsError.code)
             let message = SdkGoogleSignInFailureMessage(
                 SdkGoogleSignInFailureSourceApple,
                 nsError.domain,
                 nsError.code,
                 String(localized: "There was an error logging in")
             )
             if !message.isEmpty {
                 viewModel.setLoginErrorMessage(message)
             }
         }
        
        
    }
    
    /// Google or Apple through the browser (the direct-download build, which
    /// has neither native flow): the provider's authorize page opens in the
    /// default browser and the rest continues on the urnetwork://oauth/<provider>
    /// return (handleBrowserSsoReturn), or the attempt times out.
    private func handleBrowserSignIn(_ provider: BrowserSsoProvider) {
        #if os(macOS) && DIRECT_DOWNLOAD
        let action = provider.loginAction
        guard !viewModel.isLoginActionInFlight, let request = loginContext?.begin() else { return }
        browserRequest = request
        guard viewModel.beginLoginAction(action) else {
            return
        }
        let url = viewModel.startBrowserSso(provider, apiUrl: request.networkSpace.getApiUrl(), onTimeout: {
            guard request.isCurrent else { return }
            viewModel.setLoginErrorMessage(BrowserSso.Failure.expired.userMessage)
            viewModel.endLoginAction(action)
        })
        guard let url, NSWorkspace.shared.open(url) else {
            print("browser sign-in: could not open the \(provider.rawValue) authorize url")
            viewModel.cancelBrowserSso()
            viewModel.setLoginErrorMessage(String(localized: "There was an error logging in"))
            viewModel.endLoginAction(action)
            return
        }
        #endif
    }

    private func handleBrowserSsoReturn(_ ssoReturn: BrowserSso.Return) {
        #if os(macOS) && DIRECT_DOWNLOAD
        guard let request = browserRequest, request.isCurrent else { return }
        // Consume state/nonce and bind the request at ingress, before Task.
        let result = viewModel.createBrowserSsoAuthLoginArgs(ssoReturn)
        NetworkLoginCallback(request: request).receive(result) { result, request in
            await completeBrowserSsoReturn(result, request: request)
        }
        #endif
    }

    private func completeBrowserSsoReturn(_ result: Result<SdkAuthLoginArgs, BrowserSso.Failure>, request: NetworkLoginRequest) async {
        #if os(macOS) && DIRECT_DOWNLOAD
        switch result {
        case .success(let args):
            defer {
                if request.isCurrent { viewModel.endBrowserSsoLoginAction() }
            }
            let result = await viewModel.authLogin(args: args, request: request)
            await self.handleAuthLoginResult(result, request: request)

        case .failure(let failure):
            print("browser sign-in: rejected return: \(failure.logName)")
            // a stray or replayed return must not fail the attempt in flight
            if failure.isStray {
                return
            }
            viewModel.setLoginErrorMessage(failure.userMessage)
            viewModel.endBrowserSsoLoginAction()
        }
        #endif
    }

    /// Sign in with Microsoft or X, in the browser on every build (the api
    /// holds the provider's client, ApiBrowserSignIn): an authentication
    /// session on iOS and the macOS App Store build; the default browser on
    /// the direct-download build, which continues on the
    /// urnetwork://oauth/<provider> return (handleApiBrowserSignInReturn), or
    /// times out.
    private func handleApiBrowserSignIn(_ provider: ApiBrowserSignInProvider) async {
        let action = provider.loginAction
        guard !viewModel.isLoginActionInFlight, let request = loginContext?.begin() else { return }
        guard viewModel.beginLoginAction(action) else {
            return
        }

        #if os(macOS) && DIRECT_DOWNLOAD
        browserRequest = request
        let url = viewModel.apiBrowserSignInAttempts.begin(provider, apiUrl: request.networkSpace.getApiUrl(), onTimeout: {
            guard request.isCurrent else { return }
            viewModel.setLoginErrorMessage(BrowserSso.Failure.expired.userMessage)
            viewModel.endLoginAction(action)
        })
        guard let url, NSWorkspace.shared.open(url) else {
            print("\(provider.rawValue) sign-in: could not open the start url")
            viewModel.apiBrowserSignInAttempts.cancel()
            viewModel.setLoginErrorMessage(ApiBrowserSignIn.failedText(provider))
            viewModel.endLoginAction(action)
            return
        }
        #else
        defer {
            if request.isCurrent { viewModel.endLoginAction(action) }
        }

        #if os(iOS)
        let anchor = hostingWindow.window
        #else
        let anchor = NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first
        #endif
        guard let anchor else {
            print("\(provider.rawValue) sign-in: no window to present over")
            viewModel.setLoginErrorMessage(ApiBrowserSignIn.failedText(provider))
            return
        }

        let outcome = await ApiBrowserSignIn.signInInSession(provider, apiUrl: request.networkSpace.getApiUrl(), anchor: anchor)
        guard request.isCurrent else { return }
        await completeApiBrowserSignIn(provider, outcome, request: request)
        #endif
    }

    /// The direct-download build's Microsoft or X return, for the attempt
    /// this screen started; a return for another attempt leaves it waiting.
    private func handleApiBrowserSignInReturn(_ returnUrl: URL) {
        #if os(macOS) && DIRECT_DOWNLOAD
        guard let request = browserRequest, request.isCurrent,
              let finished = viewModel.apiBrowserSignInAttempts.finish(returnUrl) else { return }
        NetworkLoginCallback(request: request).receive(finished) { finished, request in
            defer {
                if request.isCurrent { viewModel.endLoginAction(finished.provider.loginAction) }
            }
            await completeApiBrowserSignIn(finished.provider, finished.outcome, request: request)
        }
        #endif
    }

    /// Signs in with the identity token as with Google's, the new network
    /// included (handleAuthLoginResult); a cancel shows nothing.
    private func completeApiBrowserSignIn(_ provider: ApiBrowserSignInProvider, _ outcome: ApiBrowserSignIn.Outcome, request: NetworkLoginRequest) async {
        switch outcome {
        case .signedIn(let idToken):
            let result = await viewModel.authLogin(args: viewModel.createApiBrowserAuthLoginArgs(provider, idToken: idToken), request: request)
            await self.handleAuthLoginResult(result, request: request)
        case .cancelled, .notThisAttempt:
            break
        case .failed(let message):
            viewModel.setLoginErrorMessage(message)
        }
    }

    /// `failureMessage` replaces the generic line for a failure that has its
    /// own words (bittensorSignInFailureText), as the account's cap of active
    /// sessions does (SessionLimitReachedError) and a refusal the server
    /// worded (SignInRefusedError).
    private func handleAuthLoginResult(_ authLoginResult: AuthLoginResult, request: NetworkLoginRequest, failureMessage: String? = nil) async {
        guard request.isCurrent else { return }
        
        switch authLoginResult {
            
        case .login(let authJwt):
            await handleSuccess(authJwt, request)
            break
            
        case .promptPassword(let loginResult):
            viewModel.setIsCheckingUserAuth(false)
            navigate(.password(loginResult.userAuth))
            break

        case .create(let authLoginArgs, let networkName):
            viewModel.setIsCheckingUserAuth(false)

            if authLoginArgs.walletAuth != nil {
                // the wallet challenge behind authLoginArgs was already
                // consumed by the /auth/login call that just returned this
                // .create case — fetch and sign a brand-new one before
                // creating the network. Which wallet flow to re-arm depends
                // on which one the user actually signed in with, not just
                // "any wallet" - bittensor and solana each need their own
                // challenge fetch and reopen the right sign-in surface.
                viewModel.isSigningForCreateNetwork = true
                if authLoginArgs.walletAuth?.blockchain == SdkTAO {
                    // the second signature, from the same wallet, over a
                    // challenge bound to the address that signed in
                    await viewModel.bittensorConnector.choose(
                        walletId: viewModel.bittensorConnector.lastWalletId ?? SdkBittensorWalletTalisman,
                        purpose: SdkBittensorWalletPurposeCreate,
                        expectedAddress: authLoginArgs.walletAuth?.publicKey ?? "",
                        isCurrent: { request.isCurrent }
                    )
                } else {
                    let ok = await viewModel.prepareSolanaChallenge(
                        walletAddress: authLoginArgs.walletAuth?.publicKey,
                        request: request
                    )
                    guard request.isCurrent else { return }
                    if ok {
                        viewModel.setPresentSigninWithSolanaSheet(true)
                    } else {
                        viewModel.isSigningForCreateNetwork = false
                    }
                }
            } else {
                // the sign-up's network name starts with the one the server
                // suggests: a new X account's handle, "" otherwise
                navigate(.createNetwork(authLoginArgs, networkName: networkName))
            }
            break

        case .verificationRequired(let userAuth):
            viewModel.setIsCheckingUserAuth(false)
            // nothing produces this result with a send error
            navigate(.verify(userAuth, sendNotice: .sent))
            break

        case .incorrectAuth(let authAllowedErr):
            viewModel.setIsCheckingUserAuth(false)
            viewModel.setLoginErrorMessage(authAllowedErr)
            // in the guest-upgrade flow this view is presented as a sheet over the
            // app, where the inline error can be obscured — also surface a snackbar
            // (device is non-nil only during guest upgrade, nil for initial login)
            if deviceManager.device != nil {
                snackbarManager.showSnackbar(message: authAllowedErr)
            }
            break

        case .failure(let error):
            print("auth login error: \(error.localizedDescription)")
            viewModel.setIsCheckingUserAuth(false)
            // the account's cap of active sessions says how to free one, and
            // a refusal the server worded says why (signInFailureText)
            let message = signInFailureText(error, failureMessage: failureMessage)
            viewModel.setLoginErrorMessage(message)
            loginContext?.fail(error)
            if deviceManager.device != nil {
                snackbarManager.showSnackbar(message: message)
            }
            break
            
        }
    }
    
    private func handleBittensorSignIn() {
        guard let request = loginContext?.begin() else { return }
        bittensorRequest = request
        viewModel.bittensorConnector.onProof = { proof in
            await handleBittensorProof(proof, request: request)
        }
        viewModel.isSigningForCreateNetwork = false
        viewModel.bittensorConnector.presentChooser()
    }

    /// Closes the Solana sheet and ends its wallet attempt.
    private func closeSolanaSignIn() {
        if let request = solanaRequest { viewModel.finishSolanaAttempt(request: request) }
        solanaAttempt = nil
        #if os(macOS)
        // a request that ended meanwhile leaves the sheet open
        viewModel.presentSigninWithSolanaSheet = false
        #endif
    }

    private func cancelBittensorSignIn() {
        viewModel.bittensorConnector.cancel()
        viewModel.isSigningForCreateNetwork = false
    }

    /// A proof the SDK session accepted: sign in, or (purpose create) the
    /// second signature that creates the network.
    private func handleBittensorProof(_ proof: BittensorWalletProofInfo, request: NetworkLoginRequest) async {
        guard request.isCurrent else { return }
        let args = viewModel.createBittensorAuthLoginArgs(proof)

        if proof.purpose == SdkBittensorWalletPurposeCreate {
            viewModel.isSigningForCreateNetwork = false
            // the create names the wallet when it refuses a signature from
            // another account
            navigate(.createNetwork(args, bittensorWalletId: proof.walletId))
            return
        }

        guard viewModel.beginLoginAction(.bittensor) else {
            return
        }

        defer {
            if request.isCurrent { viewModel.endLoginAction(.bittensor) }
        }

        let result = await viewModel.authLogin(args: args, request: request)
        // a pasted signature from another account than the entered address
        await self.handleAuthLoginResult(
            result,
            request: request,
            failureMessage: bittensorSignInFailureText(result, walletId: proof.walletId)
        )
    }
    
}

/// Why a sign-in didn't work stands under the buttons, which fill a small
/// screen: the page moves to the line when it comes, and VoiceOver says it.
private struct LoginErrorInView: ViewModifier {

    static let line = "login.error"

    let message: String?

    func body(content: Content) -> some View {
        ScrollViewReader { page in
            content
                .onChange(of: message) { message in
                    guard let message, !message.isEmpty else { return }
                    // the line has its place once this update is drawn
                    DispatchQueue.main.async {
                        page.scrollTo(Self.line)
                    }
                    KitAnnouncement.say(message)
                }
        }
    }
}

private struct LoginInitialFormView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    @Binding var userAuth: String
    let handleUserAuth: () async -> Void
    // the single sign-on stack, in order (SsoSignInMethodsModel)
    let ssoRows: [SsoSignInRow]
    // a tap on a service that is switched off
    let explainSsoOff: (SsoProvider) -> Void
    let beginAppleLogin: () -> NetworkLoginRequest?
    let handleAppleLoginResult: @MainActor (Result<ASAuthorization, Error>, NetworkLoginRequest) async -> Void
    let handleGoogleSignInButton: () async -> Void
    let handleBrowserSignIn: (BrowserSsoProvider) -> Void
    let handleApiBrowserSignIn: (ApiBrowserSignInProvider) async -> Void
    // Get started is enabled (the sdk's ClassifyUserAuth). A phone number in a
    // format the login does not send keeps it enabled, and it says how to
    // write it.
    let canContinue: Bool
    let activeLoginAction: LoginInitialView.LoginAction?
    let isLoginActionInFlight: Bool
    let loginErrorMessage: String?
    let deviceExists: Bool
    let presentSignInWithSolanaSheet: () -> Void
    let signInWithBittensor: () -> Void
    // nil while no code can be used
    let presentAuthCodeLogin: (() -> Void)?

    let presentSeedphraseLogin: () -> Void
    // nil where no account is made
    let presentCreateInstant: (() -> Void)?
    // "Change Network API": its sheet is the page's, above the layout switch.
    // nil where the api stays
    let presentNetworkServer: (() -> Void)?
    
    // The login stack rule shared by every app: the full-width single
    // sign-on buttons (Google, Apple, Microsoft, X: the ones the server
    // has and this build runs) and Create Instant Account, then the
    // remaining methods as square icon tiles four per row with each row
    // filled (Secret key, Auth code, Bittensor, Solana), then the "or"
    // divider and the email / phone form.
    var body: some View {
        
        VStack {
            
            LoginFullButtons(
                ssoRows: ssoRows,
                explainSsoOff: explainSsoOff,
                beginAppleLogin: beginAppleLogin,
                handleAppleLoginResult: handleAppleLoginResult,
                handleGoogleSignInButton: handleGoogleSignInButton,
                handleBrowserSignIn: handleBrowserSignIn,
                handleApiBrowserSignIn: handleApiBrowserSignIn,
                presentCreateInstant: presentCreateInstant,
                activeLoginAction: activeLoginAction,
                isLoginActionInFlight: isLoginActionInFlight
            )
            
            Spacer()
                .frame(height: LoginStackMetrics.gap)
            
            LoginTiles(
                presentSeedphraseLogin: presentSeedphraseLogin,
                presentAuthCodeLogin: presentAuthCodeLogin,
                signInWithBittensor: signInWithBittensor,
                presentSignInWithSolanaSheet: presentSignInWithSolanaSheet,
                activeLoginAction: activeLoginAction,
                isLoginActionInFlight: isLoginActionInFlight
            )
            
            Spacer()
                .frame(height: KitSpace.s)
            
            UrInlineErrorText(message: loginErrorMessage)
                .id(LoginErrorInView.line)
            
            Spacer()
                .frame(height: KitSpace.l)
            
            Text("or", comment: "Referring to the two options 'Get started' *or* 'Login with Apple'")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            
            Spacer()
                .frame(height: KitSpace.l)
         
            #if os(iOS)
            UrTextField(
                text: $userAuth,
                label: "Email or phone number",
                placeholder: "Enter your phone number or email",
                isEnabled: !isLoginActionInFlight,
                onTextChange: { newValue in
                    // Filter whitespace
                    if newValue.contains(" ") {
                        userAuth = newValue.filter { !$0.isWhitespace }
                    }
                },
                keyboardType: .emailAddress,
                submitLabel: .continue,
                onSubmit: {
                    if !isLoginActionInFlight {
                        Task {
                            await handleUserAuth()
                        }
                    }
                    
                },
                accessibilityIdentifier: "acceptance.password.user"
            )
            #elseif os(macOS)
            UrTextField(
                text: $userAuth,
                label: "Email or phone number",
                placeholder: "Enter your phone number or email",
                isEnabled: !isLoginActionInFlight,
                onTextChange: { newValue in
                    // Filter whitespace
                    if newValue.contains(" ") {
                        userAuth = newValue.filter { !$0.isWhitespace }
                    }
                },
                submitLabel: .continue,
                onSubmit: {
                    if !isLoginActionInFlight {
                        Task {
                            await handleUserAuth()
                        }
                    }
                    
                },
                accessibilityIdentifier: "acceptance.password.user"
            )
            #endif
            
            Spacer()
                .frame(height: KitSpace.l)
            
            UrButton(
                text: "Get started",
                action: {
                    Task {
                        await handleUserAuth()
                    }
                },
                enabled: canContinue && !isLoginActionInFlight,
                isProcessing: activeLoginAction == .userAuth,
                accessibilityIdentifier: "acceptance.password.next"
            )

            TeamSignInPart(address: userAuth, isEnabled: !isLoginActionInFlight)
            
            Spacer()
                .frame(height: KitSpace.s)

            HStack {
                if let presentNetworkServer {
                    Button(action: presentNetworkServer) {
                        Text("Change Network API")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoginActionInFlight)
                }

                Spacer()
            }
            
            Spacer()
                .frame(height: KitSpace.s)

            // optional: where the user connects from (ingress DNS), and the
            // can't-reach prompt
            HStack {
                ConnectionRegionLoginControl(enabled: !isLoginActionInFlight)
                Spacer()
            }

        }
        .frame(maxWidth: 400)
    }
}

// The full-width buttons: the single sign-on stack (SsoSignInMethodsModel:
// Google, Apple, Microsoft and X, the ones the server has and this build runs)
// in one look (SsoSignInButton), then Create Instant Account.
private struct LoginFullButtons: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let ssoRows: [SsoSignInRow]
    let explainSsoOff: (SsoProvider) -> Void
    let beginAppleLogin: () -> NetworkLoginRequest?
    let handleAppleLoginResult: @MainActor (Result<ASAuthorization, Error>, NetworkLoginRequest) async -> Void
    let handleGoogleSignInButton: () async -> Void
    let handleBrowserSignIn: (BrowserSsoProvider) -> Void
    let handleApiBrowserSignIn: (ApiBrowserSignInProvider) async -> Void
    let presentCreateInstant: (() -> Void)?
    let activeLoginAction: LoginInitialView.LoginAction?
    let isLoginActionInFlight: Bool
    
    var body: some View {
        
        VStack(spacing: LoginStackMetrics.gap) {

            ForEach(ssoRows) { row in
                if row.off {
                    // in its place, greyed: the tap starts no sign-in and
                    // says what to do
                    SsoSignInButton(provider: row.provider, enabled: !isLoginActionInFlight, isOff: true) {
                        explainSsoOff(row.provider)
                    }
                } else {
                    ssoButton(row.provider)
                }
            }
            
            // Instant create account button
            if let presentCreateInstant {
                UrButton(
                    text: "Create Instant Account",
                    action: presentCreateInstant,
                    style: .secondary,
                    enabled: !isLoginActionInFlight,
                    leadingSystemImage: "bolt.fill",
                    accessibilityIdentifier: "acceptance.login.instant"
                )
            }
            
        }
        
    }

    // A provider's button on this build's flow for it: its spinner while its
    // sign-in is in flight, dimmed while another one is.
    @ViewBuilder
    private func ssoButton(_ provider: SsoProvider) -> some View {
        let isProcessing = activeLoginAction == provider.loginAction
        switch provider {
        case .google:
            SsoSignInButton(provider: .google, enabled: !isLoginActionInFlight, isProcessing: isProcessing) {
                if Config.isGoogleSignInConfigured {
                    Task {
                        await handleGoogleSignInButton()
                    }
                } else {
                    // the direct-download build, which has no Google OAuth
                    // client of its own, signs in with Google through the
                    // browser (BrowserSso), with the ur.io web client
                    handleBrowserSignIn(.google)
                }
            }
        case .apple:
            if Config.isAppleSignInConfigured {
                // the native request, on iOS and the macOS App Store build
                NetworkLoginAppleButton(
                    begin: beginAppleLogin,
                    complete: handleAppleLoginResult,
                    enabled: !isLoginActionInFlight,
                    isProcessing: isProcessing
                )
            } else {
                // the direct-download build, whose Developer ID profile has no
                // applesignin entitlement, signs in with Apple through the
                // browser (BrowserSso), like Windows and Linux
                SsoSignInButton(provider: .apple, enabled: !isLoginActionInFlight, isProcessing: isProcessing) {
                    handleBrowserSignIn(.apple)
                }
            }
        case .microsoft:
            // every build: through the browser, with the api's client
            // (ApiBrowserSignIn)
            SsoSignInButton(provider: .microsoft, enabled: !isLoginActionInFlight, isProcessing: isProcessing) {
                Task {
                    await handleApiBrowserSignIn(.microsoft)
                }
            }
        case .x:
            SsoSignInButton(provider: .x, enabled: !isLoginActionInFlight, isProcessing: isProcessing) {
                Task {
                    await handleApiBrowserSignIn(.x)
                }
            }
        }
    }
}

private enum LoginTileIcon {
    case system(String)
    case asset(String)
    case glyph(String)
}

private struct LoginTileSpec: Identifiable {
    let id: String
    let caption: LocalizedStringKey
    let icon: LoginTileIcon
    let action: () -> Void
    // the login action this tile starts, for its in-flight spinner
    let loginAction: LoginInitialView.LoginAction?
    let accessibilityIdentifier: String
}

// The remaining sign-in methods as square icon tiles: four per row, each
// row's tiles stretched to fill it, the rows as wide as the pills above.
private struct LoginTiles: View {
    
    #if os(iOS)
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel
    #endif
    
    let presentSeedphraseLogin: () -> Void
    // nil while no code can be used
    let presentAuthCodeLogin: (() -> Void)?
    let signInWithBittensor: () -> Void
    let presentSignInWithSolanaSheet: () -> Void
    let activeLoginAction: LoginInitialView.LoginAction?
    let isLoginActionInFlight: Bool
    
    // The Solana tile is always the fourth small button, like every other
    // platform's login stack. iOS deep links into an installed wallet app
    // (Phantom or Solflare); the tap tells the user when there is none.
    // macOS routes through the ur.io/wallet-connect bridge.
    private var showSolana: Bool { true }
    
    private var tiles: [LoginTileSpec] {
        var list: [LoginTileSpec] = [
            LoginTileSpec(
                id: "secret_key",
                caption: "Seed",
                icon: .system("key.fill"),
                action: presentSeedphraseLogin,
                loginAction: nil,
                accessibilityIdentifier: "acceptance.login.secret"
            )
        ]
        if let presentAuthCodeLogin {
            list.append(LoginTileSpec(
                id: "auth_code",
                caption: "Auth code",
                icon: .asset("ur.symbols.auth_code"),
                action: presentAuthCodeLogin,
                loginAction: nil,
                accessibilityIdentifier: "acceptance.login.authcode"
            ))
        }
        list.append(
            // Bittensor sign in picks Talisman, TAO.com or WalletConnect, then
            // signs through the browser bridge (macOS Talisman, WalletConnect)
            // or the manual form, so it does not depend on an installed wallet
            // app
            LoginTileSpec(
                id: "bittensor",
                caption: "Bittensor",
                icon: .glyph("τ"),
                action: signInWithBittensor,
                loginAction: .bittensor,
                accessibilityIdentifier: "acceptance.login.bittensor"
            )
        )
        if showSolana {
            list.append(
                LoginTileSpec(
                    id: "solana",
                    caption: "Solana",
                    icon: .asset("solana.gradient.logo"),
                    action: presentSignInWithSolanaSheet,
                    loginAction: .solana,
                    accessibilityIdentifier: "acceptance.login.solana"
                )
            )
        }
        return list
    }
    
    // rows of four, in order
    private var rows: [[LoginTileSpec]] {
        let all = tiles
        return stride(from: 0, to: all.count, by: LoginStackMetrics.tilesPerRow).map { start in
            Array(all[start..<min(start + LoginStackMetrics.tilesPerRow, all.count)])
        }
    }
    
    var body: some View {
        VStack(spacing: KitSpace.s) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: KitSpace.s) {
                    ForEach(row) { tile in
                        LoginTileButton(
                            spec: tile,
                            activeLoginAction: activeLoginAction,
                            isLoginActionInFlight: isLoginActionInFlight
                        )
                    }
                }
            }
        }
    }
}

private struct LoginTileButton: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let spec: LoginTileSpec
    let activeLoginAction: LoginInitialView.LoginAction?
    let isLoginActionInFlight: Bool
    
    private var isActive: Bool {
        spec.loginAction != nil && activeLoginAction == spec.loginAction
    }
    
    var body: some View {
        Button(action: spec.action) {
            VStack(spacing: KitSpace.s) {
                ZStack {
                    if isActive {
                        KitSpinner(isInline: true, color: ThemePalette.inkColor)
                    } else {
                        icon
                    }
                }
                .frame(height: LoginStackMetrics.tileIcon)
                
                Text(spec.caption)
                    .foregroundColor(themeManager.currentTheme.inverseTextColor)
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: LoginStackMetrics.tileHeight)
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))
        .buttonStyle(.plain)
        .opacity(isLoginActionInFlight && !isActive ? KitColor.disabledOpacity : 1)
        .disabled(isLoginActionInFlight)
        .accessibilityIdentifier(spec.accessibilityIdentifier)
    }
    
    @ViewBuilder
    private var icon: some View {
        switch spec.icon {
        case .system(let name):
            Image(systemName: name)
                .resizable()
                .scaledToFit()
                .foregroundColor(themeManager.currentTheme.inverseTextColor)
                .frame(width: LoginStackMetrics.tileIcon, height: LoginStackMetrics.tileIcon)
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: LoginStackMetrics.tileIcon, height: LoginStackMetrics.tileIcon)
        case .glyph(let text):
            Text(text)
                .foregroundColor(themeManager.currentTheme.inverseTextColor)
                .font(Font.system(size: LoginStackMetrics.tileIcon, weight: .bold))
        }
    }
}

//#Preview {
//    ZStack {
//        LoginInitialView(
//            api: nil,
//            navigate: {_ in },
//            handleSuccess: {_ in },
//        )
//    }
//    .environmentObject(ThemeManager.shared)
//    .background(ThemeManager.shared.currentTheme.backgroundColor)
//}
