//
//  AddAuthSheet.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk
import AuthenticationServices
import GoogleSignIn

struct AddAuthSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var connectWalletProviderViewModel: ConnectWalletProviderViewModel
    // the api origin a browser sign-in starts on (Microsoft and X on every
    // build, Google and Apple on the direct-download build)
    @EnvironmentObject var deviceManager: DeviceManager
    #if os(macOS) && DIRECT_DOWNLOAD
    // the Google or Apple browser flow (BrowserSso) and the Microsoft or X
    // browser attempt of the direct-download build: the return
    // NetworkApp.onOpenURL routes here
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @State private var browserSsoAttempts = BrowserSsoAttemptStore()
    @State private var browserSsoTimeoutTask: Task<Void, Never>?
    @State private var apiBrowserSignInAttempts = ApiBrowserSignInAttempts()
    #endif
    #if os(iOS)
    // Google, Microsoft and X sign-in present in this sheet's own window
    @State private var hostingWindow = HostingWindow()
    #endif
    // the login screen's single sign-on stack (SsoSignInStack): the sdk's
    // default list of the providers this build runs, with no request to the
    // api
    private let ssoProviders: [SsoProvider] = SsoSignInStack.providers(buildProviders: SsoSignInStack.buildProviders)
    
    let api: UrApiServiceProtocol
    let networkUserViewModel: NetworkUserViewModel?
    /// Called once a sign-in method was added: an Apple, Google or wallet
    /// sign-in when AddAuth succeeds, an email or phone once its code is
    /// verified (a legacy guest's in-place conversion re-signs its jwt here).
    var onAdded: (() -> Void)?
    /// Called when the sheet closes on the code step: the email or phone is on
    /// the network but not verified yet (verified at its first sign-in instead).
    var onClosedUnverified: (() -> Void)?

    @StateObject private var verifyModel: AddedSignInVerifyModel
    @StateObject private var bittensorFlow: AddAuthBittensorFlow

    // counts a rate limit down and ends the resend hold
    private let verifyTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    // Keyboard state of the code field
    @FocusState private var isCodeFieldFocused: Bool

    /// `codeUserAuth`: an email or phone added before whose code was never
    /// entered; the sheet opens on its code and sends a new one. "" for none.
    init(
        api: UrApiServiceProtocol,
        networkUserViewModel: NetworkUserViewModel?,
        codeUserAuth: String = "",
        onAdded: (() -> Void)? = nil,
        onClosedUnverified: (() -> Void)? = nil
    ) {
        self.api = api
        self.networkUserViewModel = networkUserViewModel
        self.onAdded = onAdded
        self.onClosedUnverified = onClosedUnverified
        _verifyModel = StateObject(wrappedValue: AddedSignInVerifyModel(api: api, codeUserAuth: codeUserAuth))
        _bittensorFlow = StateObject(wrappedValue: AddAuthBittensorFlow(api: api))
    }

    @State private var email: String = ""
    @State private var password: String = ""
    @State private var isAdding: Bool = false
    @State private var selectedMethod: AddAuthSheetMethod = .email
    @State private var addError: String?
    @State private var walletConnectionTask: Task<Void, Never>?
    // the network the attempt is for, signed in as it started
    // (addAuth(_:askedBy:))
    @State private var askedByNetworkId: String?
    // Google's, Microsoft's or X's sign-in, waiting for the provider's page
    @State private var providerSignInTask: Task<Void, Never>?
    @State private var selectedWalletChain: AddAuthWalletChain = .solana
    
    var body: some View {
        NavigationStack {
            ScrollView {
                if let userAuth = verifyModel.userAuth {
                    verifyCodeView(userAuth: userAuth)
                        .padding(KitSpace.l)
                } else {
                    VStack(alignment: .leading, spacing: KitSpace.l) {
                    
                        Text("Add a sign-in method")
                            .font(themeManager.currentTheme.secondaryTitleFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    
                        Text("Link another way to sign in to your account.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    
                        Spacer().frame(height: KitSpace.l)
                    
                        Picker("Method", selection: $selectedMethod) {
                            // the login screen's single sign-on stack, in its
                            // order, then a wallet and an email. The
                            // direct-download build offers Apple and Google
                            // through the browser instead of the native SDKs
                            // (BrowserSso)
                            ForEach(addAuthSheetMethods(ssoProviders: ssoProviders), id: \.self) { method in
                                switch method {
                                case .google:
                                    Text("Google").tag(method)
                                case .apple:
                                    Text("Apple").tag(method)
                                case .microsoft:
                                    Text("Microsoft").tag(method)
                                case .x:
                                    Text("X").tag(method)
                                case .wallet:
                                    Text("Wallet").tag(method)
                                case .email:
                                    Text("Email").tag(method)
                                }
                            }
                        }
                        .pickerStyle(.menu)
                    
                        if selectedMethod == .apple {
                            appleSignInView
                        } else if selectedMethod == .google {
                            googleSignInView
                        } else if selectedMethod == .microsoft {
                            apiBrowserSignInView(.microsoft)
                        } else if selectedMethod == .x {
                            apiBrowserSignInView(.x)
                        } else if selectedMethod == .wallet {
                            walletSignInView
                        } else if selectedMethod == .email {
                            emailFields
                        }
                    
                        if let error = addError ?? (selectedMethod == .wallet && selectedWalletChain == .bittensor ? bittensorFlow.addError : nil) {
                            Text(error)
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.dangerColor)
                        }
                    
                        if selectedMethod == .email {
                            Spacer().frame(height: KitSpace.l)
                        
                            UrButton(
                                text: "Add Sign-In Method",
                                action: {
                                    Task {
                                        await addAuth()
                                    }
                                },
                                enabled: !isAdding && formValid,
                                isProcessing: isAdding
                            )
                        }
                    }
                    .padding(KitSpace.l)
                }
            }
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            #if os(iOS)
            .readsHostingWindow(hostingWindow)
            #endif
            .onReceive(verifyTimer) { _ in
                verifyModel.tick()
            }
            .task {
                await verifyModel.sendFirstCode()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onDisappear {
                if verifyModel.awaitingCode {
                    // the sign-in is on the network but not verified; the
                    // first sign-in with it asks for a code instead
                    onClosedUnverified?()
                }
                walletConnectionTask?.cancel()
                walletConnectionTask = nil
                bittensorFlow.cancel()
                endProviderSignIn()
                #if os(macOS) && DIRECT_DOWNLOAD
                cancelBrowserSignIn()
                #endif
            }
            .onOpenURL { url in
                // a Phantom or Solflare hand-back for the sheet's Solana wallet
                handleSolanaWalletReturn(url)
                // a Bittensor bridge hand-back (urnetwork://bittensor-sign-message)
                // for the sheet's own "add" session; any other purpose is ignored
                Task {
                    _ = await bittensorFlow.handleOpenUrl(url)
                }
            }
            .onAppear {
                bittensorFlow.onAdded = {
                    _ = await networkUserViewModel?.refreshNetworkUser()
                    await signInAdded(.wallet, userAuth: "", message: String(localized: "Wallet sign-in method added"))
                }
                bittensorFlow.onUnsure = {
                    _ = await networkUserViewModel?.refreshNetworkUser()
                }
            }
            #if os(macOS) && DIRECT_DOWNLOAD
            // the api's oauth callback handing a Google or Apple browser
            // sign-in back: only the attempt this sheet started is accepted
            .onReceive(deepLinkRouter.$pendingBrowserSso) { ssoReturn in
                guard ssoReturn != nil, let ssoReturn = deepLinkRouter.consumeBrowserSso() else { return }
                Task {
                    await completeBrowserSignIn(ssoReturn)
                }
            }
            // the api's callback handing a Microsoft or X browser sign-in
            // back, taken only while this sheet's attempt waits for it
            .onReceive(deepLinkRouter.$pendingApiBrowserSignIn) { returnUrl in
                guard returnUrl != nil, apiBrowserSignInAttempts.isPending,
                      let returnUrl = deepLinkRouter.consumeApiBrowserSignIn(),
                      let finished = apiBrowserSignInAttempts.finish(returnUrl) else { return }
                Task {
                    await completeApiBrowserSignIn(finished.provider, finished.outcome)
                }
            }
            #endif
        }
    }
    
    @Environment(\.dismiss) private var dismiss

    // the login screen's flows on this build (LoginFullButtons)
    private var appleFlow: AddAuthProviderFlow {
        addAuthProviderFlow(nativeConfigured: Config.isAppleSignInConfigured, browserAvailable: Config.isBrowserSignInAvailable)
    }

    private var googleFlow: AddAuthProviderFlow {
        addAuthProviderFlow(nativeConfigured: Config.isGoogleSignInConfigured, browserAvailable: Config.isBrowserSignInAvailable)
    }

    private var formValid: Bool {
        switch selectedMethod {
        case .email:
            return !email.isEmpty && SdkPasswordLongEnough(password)
        default:
            return true
        }
    }
    
    // MARK: - Apple Sign-In
    
    private var appleSignInView: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Sign in with your Apple ID to add it as a sign-in method.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            
            switch appleFlow {
            case .native:
                // iOS and the macOS App Store build: the native request, as
                // at login, in the stack's look
                SsoAppleSignInButton(
                    enabled: !isAdding,
                    isProcessing: isAdding,
                    request: { request in
                        askedByNetworkId = api.signedInNetworkId
                        request.requestedScopes = [.email]
                    },
                    completion: { result in
                        Task {
                            await handleAppleResult(result)
                        }
                    }
                )
            case .browser:
                // the direct-download build: Apple's own web flow in the browser
                SsoSignInButton(provider: .apple, enabled: !isAdding, isProcessing: isAdding) {
                    startBrowserSignIn(.apple)
                }
            case .unavailable:
                EmptyView()
            }
        }
    }
    
    // MARK: - Google Sign-In
    
    private var googleSignInView: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Sign in with Google to add it as a sign-in method.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            
            SsoSignInButton(provider: .google, enabled: !isAdding, isProcessing: isAdding) {
                if googleFlow == .browser {
                    // the direct-download build: Google's web flow in the browser
                    startBrowserSignIn(.google)
                } else {
                    providerSignInTask = Task {
                        await handleGoogleSignIn()
                    }
                }
            }
        }
    }

    // MARK: - Microsoft and X Sign-In

    private func apiBrowserSignInView(_ provider: ApiBrowserSignInProvider) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text(apiBrowserSignInHint(provider))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            // the browser on every build, with the api's client (ApiBrowserSignIn)
            SsoSignInButton(provider: provider.ssoProvider, enabled: !isAdding, isProcessing: isAdding) {
                startApiBrowserSignIn(provider)
            }
        }
    }

    private func apiBrowserSignInHint(_ provider: ApiBrowserSignInProvider) -> String {
        switch provider {
        case .microsoft:
            return String(localized: "Sign in with Microsoft to add it as a sign-in method.")
        case .x:
            return String(localized: "Sign in with X to add it as a sign-in method.")
        }
    }

    private func apiBrowserSignInAddedText(_ provider: ApiBrowserSignInProvider) -> String {
        switch provider {
        case .microsoft:
            return String(localized: "Microsoft sign-in method added")
        case .x:
            return String(localized: "X sign-in method added")
        }
    }

    /// An authentication session on iOS and the macOS App Store build; the
    /// default browser on the direct-download build, which continues on the
    /// urnetwork://oauth/<provider> return the router hands this sheet, or
    /// times out.
    private func startApiBrowserSignIn(_ provider: ApiBrowserSignInProvider) {
        beginAttempt()
        #if os(macOS) && DIRECT_DOWNLOAD
        let url = apiBrowserSignInAttempts.begin(provider, apiUrl: deviceManager.activeApiUrl, onTimeout: {
            addError = BrowserSso.Failure.expired.userMessage
            isAdding = false
        })
        guard let url, NSWorkspace.shared.open(url) else {
            apiBrowserSignInAttempts.cancel()
            addError = String(localized: "Could not open the browser. Please try again.")
            isAdding = false
            return
        }
        #else
        #if os(iOS)
        let anchor = hostingWindow.window
        #else
        let anchor = NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first
        #endif
        guard let anchor else {
            addError = ApiBrowserSignIn.failedText(provider)
            isAdding = false
            return
        }
        let apiUrl = deviceManager.activeApiUrl
        providerSignInTask = Task {
            let outcome = await ApiBrowserSignIn.signInInSession(provider, apiUrl: apiUrl, anchor: anchor)
            await completeApiBrowserSignIn(provider, outcome)
        }
        #endif
    }

    /// Adds the identity token the way the Google and Apple tokens are added;
    /// a cancel shows nothing.
    private func completeApiBrowserSignIn(_ provider: ApiBrowserSignInProvider, _ outcome: ApiBrowserSignIn.Outcome) async {
        switch outcome {
        case .signedIn(let idToken):
            do {
                let args = SdkAddAuthArgs()
                args.authJwt = idToken
                args.authJwtType = provider.authJwtType

                guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                    isAdding = false
                    return
                }
                isAdding = false
                _ = await networkUserViewModel?.refreshNetworkUser()
                await signInAdded(provider.ssoProvider.addAuthSheetMethod, userAuth: "", message: apiBrowserSignInAddedText(provider))
            } catch(let error) {
                await addFailed(error, generic: ApiBrowserSignIn.failedText(provider))
            }
        case .cancelled, .notThisAttempt:
            isAdding = false
        case .failed(let message):
            isAdding = false
            addError = message
        }
    }

    // MARK: - Browser Sign-In (direct-download build)

    /// Opens the provider's authorize page in the default browser; the rest
    /// continues on the urnetwork://oauth/<provider> return
    /// (completeBrowserSignIn), or the attempt times out.
    private func startBrowserSignIn(_ provider: BrowserSsoProvider) {
        #if os(macOS) && DIRECT_DOWNLOAD
        beginAttempt()
        let attempt = browserSsoAttempts.begin(provider)
        guard let url = BrowserSso.authorizeURL(provider, apiUrl: deviceManager.activeApiUrl, state: attempt.state, nonce: attempt.nonce),
              NSWorkspace.shared.open(url) else {
            browserSsoAttempts.cancel()
            addError = String(localized: "Could not open the browser. Please try again.")
            isAdding = false
            return
        }
        browserSsoTimeoutTask?.cancel()
        let timeout = browserSsoAttempts.timeout
        browserSsoTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, browserSsoAttempts.pending == attempt else {
                return
            }
            browserSsoAttempts.cancel()
            addError = BrowserSso.Failure.expired.userMessage
            isAdding = false
        }
        #endif
    }

    private func cancelBrowserSignIn() {
        #if os(macOS) && DIRECT_DOWNLOAD
        browserSsoTimeoutTask?.cancel()
        browserSsoTimeoutTask = nil
        browserSsoAttempts.cancel()
        apiBrowserSignInAttempts.cancel()
        #endif
    }

    private func completeBrowserSignIn(_ ssoReturn: BrowserSso.Return) async {
        #if os(macOS) && DIRECT_DOWNLOAD
        let verdict = browserSsoAttempts.take(ssoReturn)
        if browserSsoAttempts.pending == nil {
            browserSsoTimeoutTask?.cancel()
            browserSsoTimeoutTask = nil
        }
        switch verdict {
        case .success(let idToken):
            do {
                // the identity token the way the native flows hand it over
                let args = SdkAddAuthArgs()
                args.authJwt = idToken
                args.authJwtType = ssoReturn.provider.rawValue

                guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                    isAdding = false
                    return
                }
                isAdding = false
                _ = await networkUserViewModel?.refreshNetworkUser()
                switch ssoReturn.provider {
                case .apple:
                    await signInAdded(.apple, userAuth: "", message: String(localized: "Apple sign-in method added"))
                case .google:
                    await signInAdded(.google, userAuth: "", message: String(localized: "Google sign-in method added"))
                }
            } catch(let error) {
                await addFailed(error, generic: String(localized: "There was an error logging in"))
            }
        case .failure(let failure):
            print("browser sign-in: rejected \(ssoReturn.provider.rawValue) return: \(failure.logName)")
            // a stray or replayed return must not fail the attempt in flight
            if failure.isStray {
                return
            }
            isAdding = false
            addError = failure.userMessage
        }
        #endif
    }
    
    // MARK: - Wallet Sign-In
    
    @State private var walletStep: WalletStep = .disconnected
    
    enum WalletStep: Equatable {
        case disconnected
        case connecting
        case connected(String)  // publicKey
        case signing
        
        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }
    }
    
    @State private var walletChallengeMessage: String = ""
    
    private var walletSignInView: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitSegmented(
                label: String(localized: "Wallet"),
                options: addAuthWalletChains.map { chain in
                    switch chain {
                    case .solana:
                        return KitOption(id: chain, label: String(localized: "Solana wallet"))
                    case .bittensor:
                        return KitOption(id: chain, label: String(localized: "Bittensor wallet"))
                    }
                },
                selection: $selectedWalletChain
            )
            .disabled(isAdding || bittensorFlow.isAdding)

            switch selectedWalletChain {
            case .solana:
                solanaWalletView
            case .bittensor:
                bittensorWalletView
            }
        }
    }

    // MARK: - Bittensor Wallet

    private var bittensorWalletView: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Connect a Bittensor wallet to add it as a sign-in method.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            if bittensorFlow.isAdding {
                HStack {
                    KitSpinner()
                    Text("Connecting to wallet...")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            } else {
                // the shared chooser (login, Earnings), signing for "add"
                BittensorWalletSignView(
                    connector: bittensorFlow.connector,
                    onChoose: { walletId in
                        Task {
                            await bittensorFlow.choose(walletId: walletId)
                        }
                    },
                    onCancel: {
                        bittensorFlow.cancel()
                    }
                )
            }
        }
    }

    // MARK: - Solana Wallet

    private var solanaWalletView: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Connect a Solana wallet to add it as a sign-in method.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            
            switch walletStep {
            case .disconnected:
                HStack(spacing: KitSpace.m) {
                    Button(action: {
                        walletConnectionTask = Task {
                            await connectWallet(.phantom)
                        }
                    }) {
                        VStack {
                            Image("phantom.white.logo")
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 36, height: 36)
                                .padding(KitSpace.l)
                                .background(Color(hex: "#ab9ff2"))
                                .cornerRadius(KitRadius.group)
                            Text("Phantom")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isAdding || walletStep == .connecting)
                    
                    Button(action: {
                        walletConnectionTask = Task {
                            await connectWallet(.solflare)
                        }
                    }) {
                        VStack {
                            Image("solflare.logo")
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 36, height: 36)
                                .padding(KitSpace.l)
                                .background(ThemePalette.logoTileColor)
                                .cornerRadius(KitRadius.group)
                            Text("Solflare")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isAdding || walletStep == .connecting)
                }
                
            case .connecting:
                HStack {
                    KitSpinner()
                    Text("Connecting to wallet...")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                
            case .connected(let publicKey):
                HStack {
                    Image(systemName: "wallet.pass.fill")
                        .foregroundColor(.urGreen)
                    Text("Connected: \(publicKey.prefix(8))...")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                }
                
                if !walletChallengeMessage.isEmpty {
                    UrButton(
                        text: "Sign with Wallet",
                        action: {
                            Task {
                                await signWalletChallenge()
                            }
                        },
                        enabled: !isAdding && walletStep.isConnected,
                        isProcessing: isAdding
                    )
                }
                
            case .signing:
                HStack {
                    KitSpinner()
                    Text("Waiting for wallet signature...")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }
        }
    }
    
    private func connectWallet(_ provider: ConnectedWalletProvider) async {
        beginAttempt()
        walletStep = .connecting
        
        // Fetch the challenge first before connecting: an add challenge, on
        // the signed-in api, whose credential names the network it is for
        do {
            let challengeResult = try await api.authWalletChallenge(addAuthSolanaChallengeArgs())
            self.walletChallengeMessage = challengeResult.messageTemplate
        } catch {
            // nothing was added: the sdk's kind picks the line
            addError = apiFailureText(error, failed: String(localized: "We couldn't add the sign-in method. Try again."))
            isAdding = false
            walletStep = .disconnected
            return
        }
        
        // Check if already connected
        if connectWalletProviderViewModel.connectedPublicKey != nil {
            walletStep = .connected(connectWalletProviderViewModel.connectedPublicKey!)
            isAdding = false
            return
        }
        
        // Open wallet connection; a wallet that would not open says why
        // (failWallet)
        let opened: Bool
        switch provider {
        case .phantom:
            opened = connectWalletProviderViewModel.connectPhantomWallet(onOpenFailed: failWallet)
        case .solflare:
            opened = connectWalletProviderViewModel.connectSolflareWallet(onOpenFailed: failWallet)
        case .bittensor:
            opened = false
        @unknown default:
            opened = false
        }
        
        if !opened {
            isAdding = false
            walletStep = .disconnected
            return
        }
        
        // the connect hand-back (handleSolanaWalletReturn) sets the key
        // this polls for, or ends the attempt on its failure
        await pollForWalletConnection()
    }
    
    private func pollForWalletConnection() async {
        // Poll for up to 60 seconds for the wallet to connect back
        for _ in 0..<60 {
            if Task.isCancelled { return }
            if let pk = connectWalletProviderViewModel.connectedPublicKey {
                walletStep = .connected(pk)
                isAdding = false
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
            if Task.isCancelled { return }
        }
        addError = "Wallet connection timed out. Please try again."
        isAdding = false
        walletStep = .disconnected
    }
    
    private func signWalletChallenge() async {
        isAdding = true
        addError = nil
        walletStep = .signing
        
        guard let provider = connectWalletProviderViewModel.connectedWalletProvider else {
            // the connection is gone: the wallet's generic failure
            failWallet(.app(SdkSolanaWalletFailureWallet, provider: nil))
            return
        }
        
        let message = walletChallengeMessage
        let didStartSigning: Bool
        switch provider {
        case .phantom:
            didStartSigning = connectWalletProviderViewModel.signMessagePhantom(message: message, onOpenFailed: failWallet)
        case .solflare:
            didStartSigning = connectWalletProviderViewModel.signMessageSolflare(message: message, onOpenFailed: failWallet)
        case .bittensor:
            didStartSigning = false
        @unknown default:
            didStartSigning = false
        }
        
        // a wallet that would not open has said why (failWallet)
        if !didStartSigning {
            isAdding = false
            walletStep = .disconnected
        }
        // the sign hand-back (handleSolanaWalletReturn) completes the flow
    }

    /// A Phantom or Solflare hand-back (the wallet app on iOS, the ur.io
    /// bridge page on macOS) while the sheet waits for one: the connection,
    /// then the signature, or the failure in its place. A stray or replayed
    /// return (the bridge's Return to URnetwork, a late tab) must not connect
    /// a wallet nobody is waiting for, and a closed sheet takes none.
    private func handleSolanaWalletReturn(_ url: URL) {
        let vm = connectWalletProviderViewModel
        let host = url.host ?? ""
        switch walletStep {
        case .connecting:
            guard ["phantom-connect", "solflare-connect"].contains(host) else { return }
            vm.handleDeepLink(url, onError: failWallet)
        case .signing:
            guard ["phantom-sign-message", "solflare-sign-message"].contains(host),
                  let publicKey = vm.connectedPublicKey else { return }
            vm.handleDeepLink(
                url,
                onSignature: { signature in
                    Task {
                        await completeWalletAuth(publicKey: publicKey, signature: signature)
                    }
                },
                onError: failWallet
            )
        case .disconnected, .connected:
            return
        }
    }

    /// An add that failed: a refusal in the server's words, any other failure
    /// by the sdk's kind of it, never its own text (addAuthFailureText). One
    /// whose answer was lost may be on the account all the same, so the sign-in
    /// methods that its line names are read again.
    private func addFailed(_ error: Error, generic: String) async {
        isAdding = false
        addError = addAuthFailureText(error, generic: generic)
        if ApiFailure.of(error)?.outcomeUnknown == true {
            _ = await networkUserViewModel?.refreshNetworkUser()
        }
    }
    
    /// A Solana wallet failure (the wallet would not open, or handed back a
    /// failure): the attempt ends on its message, the sdk's words for it, and
    /// the wallet is chosen again.
    private func failWallet(_ failure: SolanaWalletFailure) {
        walletConnectionTask?.cancel()
        walletConnectionTask = nil
        isAdding = false
        walletStep = .disconnected
        addError = failure.message
    }
    
    private func completeWalletAuth(publicKey: String, signature: String) async {
        do {
            let args = SdkAddAuthArgs()
            let walletAuth = SdkWalletAuthArgs()
            walletAuth.blockchain = SdkSOL
            walletAuth.publicKey = publicKey
            walletAuth.message = walletChallengeMessage
            walletAuth.signature = signature
            args.walletAuth = walletAuth
            
            guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                isAdding = false
                walletStep = .disconnected
                return
            }
            isAdding = false
            walletStep = .disconnected
            _ = await networkUserViewModel?.refreshNetworkUser()
            await signInAdded(.wallet, userAuth: "", message: String(localized: "Wallet sign-in method added"))
        } catch(let error) {
            walletStep = .disconnected
            await addFailed(error, generic: String(localized: "We couldn't add the sign-in method. Try again."))
        }
    }
    
    // MARK: - Email Fields
    
    private var emailFields: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            UrTextField(
                text: $email,
                label: "Email",
                placeholder: "your@email.com",
                disableCapitalization: true
            )
            .keepsSheetDraft($email, as: SheetDraftName.addSignInEmail)
            
            UrTextField(
                text: $password,
                label: "Password",
                placeholder: "Enter a password",
                isSecure: true
            )
            
            Text("Password must be at least 12 characters")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
    }
    
    // MARK: - Actions

    /// An attempt starts. It is the signed-in network's.
    private func beginAttempt() {
        isAdding = true
        addError = nil
        askedByNetworkId = api.signedInNetworkId
    }

    /// The sheet closed or its network signed out: the provider's page closes
    /// with it, and nothing it still hands back is added. GoogleSignIn has no
    /// call that closes its page, so only the second half holds there. On iOS
    /// the page covers the sheet, so nobody closes the sheet under it, and
    /// only a sign-out ends the sign-in: the sheet's own disappearance could
    /// be the page showing.
    private func endProviderSignIn() {
        #if os(iOS)
        guard askedByNetworkId != api.signedInNetworkId else {
            return
        }
        #endif
        providerSignInTask?.cancel()
        providerSignInTask = nil
        AppleIdAuthorization.cancel()
    }
    
    private func handleAppleResult(_ result: Result<ASAuthorization, any Error>) async {
        isAdding = true
        addError = nil
        
        do {
            let authResult = try result.get()
            guard let credential = authResult.credential as? ASAuthorizationAppleIDCredential,
                  let idToken = credential.identityToken,
                  let idTokenString = String(data: idToken, encoding: .utf8) else {
                addError = "Could not read Apple ID token"
                isAdding = false
                return
            }
            
            let args = SdkAddAuthArgs()
            args.authJwt = idTokenString
            args.authJwtType = "apple"
            
            guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                isAdding = false
                return
            }
            isAdding = false
            _ = await networkUserViewModel?.refreshNetworkUser()
            await signInAdded(.apple, userAuth: "", message: String(localized: "Apple sign-in method added"))
        } catch(let error) {
            // Apple's own failure keeps its description
            await addFailed(error, generic: String(localized: "There was an error logging in"))
        }
    }
    
    private func handleGoogleSignIn() async {
        beginAttempt()
        
        do {
            // Google signs the nonce into the token: the server then takes the token
            // once, and only with the secret that the sdk made the nonce from and
            // sends along
            let nonce = SdkNewGoogleSignInNonce()
            #if os(iOS)
            guard let rootViewController = hostingWindow.presenter else {
                addError = "Could not get root view controller"
                isAdding = false
                return
            }
            let signInResult = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: rootViewController, hint: nil, additionalScopes: nil, nonce: nonce
            )
            #elseif os(macOS)
            guard let presentingWindow = NSApplication.shared.windows.first else {
                addError = "Could not get presenting window"
                isAdding = false
                return
            }
            let signInResult = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presentingWindow, hint: nil, additionalScopes: nil, nonce: nonce
            )
            #endif
            
            guard let idTokenString = signInResult.user.idToken?.tokenString else {
                addError = "Could not get Google ID token"
                isAdding = false
                return
            }
            
            let args = SdkAddAuthArgs()
            args.authJwt = idTokenString
            args.authJwtType = "google"
            
            guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                isAdding = false
                return
            }
            isAdding = false
            _ = await networkUserViewModel?.refreshNetworkUser()
            await signInAdded(.google, userAuth: "", message: String(localized: "Google sign-in method added"))
        } catch(let error) {
            let nsError = error as NSError
            guard nsError.domain == kGIDSignInErrorDomain else {
                await addFailed(error, generic: String(localized: "There was an error logging in"))
                return
            }
            isAdding = false
            // the sdk reads the GoogleSignIn error: the code goes to the log the
            // feedback upload carries and into the message, and a cancel of the
            // sign-in sheet shows nothing
            SdkLogGoogleSignInFailure(SdkGoogleSignInFailureSourceApple, nsError.domain, nsError.code)
            let message = SdkGoogleSignInFailureMessage(
                SdkGoogleSignInFailureSourceApple,
                nsError.domain,
                nsError.code,
                error.localizedDescription
            )
            addError = message.isEmpty ? nil : message
        }
    }
    
    private func addAuth() async {
        beginAttempt()
        
        do {
            guard let args = addAuthButtonArgs(selectedMethod, email: email, password: password) else {
                isAdding = false
                return
            }
            
            guard try await api.addAuth(args, askedBy: askedByNetworkId) else {
                isAdding = false
                return
            }
            #if os(macOS)
            SheetDrafts.shared.clear(SheetDraftName.addSignInEmail)
            #endif
            isAdding = false
            // the method now shows on the account, unverified
            _ = await networkUserViewModel?.refreshNetworkUser()
            // an email or phone is added once its code is verified (submitCode)
            await signInAdded(selectedMethod, userAuth: args.userAuth, message: String(localized: "Sign-in method added successfully"))
        } catch(let error) {
            await addFailed(error, generic: String(localized: "We couldn't add the sign-in method. Try again."))
        }
    }

    /// AddAuth succeeded: the sign-in counts as added now, or after its code.
    private func signInAdded(_ method: AddAuthSheetMethod, userAuth: String, message: String) async {
        if await verifyModel.methodAdded(method, userAuth: userAuth) {
            reportAdded(message)
        }
    }

    private func reportAdded(_ message: String) {
        snackbarManager.showSnackbar(message: message)
        onAdded?()
        dismiss()
    }

    private func submitCode() async {
        if await verifyModel.submit() {
            #if canImport(UIKit)
            hideKeyboard()
            #endif
            _ = await networkUserViewModel?.refreshNetworkUser()
            reportAdded(String(localized: "Sign-in method added successfully"))
        }
    }

    // MARK: - Verify Code

    // the login verify screen's code step (CreateNetworkVerifyView)
    @ViewBuilder
    private func verifyCodeView(userAuth: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // until a code is sent, do not say one was; the send error replaces the instructions
            if verifyModel.codeSent {
                Text(userAuth.isEmail() ? "You've got mail" : "Check your phone")
                    .font(themeManager.currentTheme.secondaryTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            } else {
                Text("Verify")
                    .font(themeManager.currentTheme.secondaryTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }

            Spacer().frame(height: KitSpace.l)

            if verifyModel.codeSent {
                Text("Tell us who you really are. Enter the code we sent you to verify your identity.")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            } else {
                UrInlineErrorText(message: verifyModel.sendErrorMessage)
            }

            Spacer().frame(height: KitSpace.xxl)

            HStack(spacing: 0) {
                ForEach(0..<verifyModel.codeCount, id: \.self) { index in
                    otpTextBox(index)
                }
            }
            .background {
                // hidden textfield which holds the code
                TextField("", text: $verifyModel.otp)
                    .onChange(of: verifyModel.otp) { newValue in
                        if newValue.count > verifyModel.codeCount {
                            verifyModel.otp = String(newValue.prefix(verifyModel.codeCount))
                        }
                        if verifyModel.otp.count == verifyModel.codeCount && !verifyModel.isVerifying && !verifyModel.isSending {
                            Task {
                                await submitCode()
                            }
                        }
                    }
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    #endif
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .blendMode(.screen)
                    .focused($isCodeFieldFocused)
                    .autocorrectionDisabled()
                    .textContentType(.oneTimeCode)
                    .disabled(verifyModel.isVerifying || verifyModel.isSending)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !verifyModel.isVerifying && !verifyModel.isSending {
                    isCodeFieldFocused.toggle()
                }
            }

            if verifyModel.isVerifying {
                Spacer().frame(height: KitSpace.m)

                KitSpinner()
                    .frame(maxWidth: .infinity)
            }

            Spacer().frame(height: KitSpace.s)

            UrInlineErrorText(message: verifyModel.otpErrorMessage)

            Spacer().frame(height: KitSpace.xxl)

            HStack {
                Text("Don't see it? ", comment: "Referring to the OTP code")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .font(themeManager.currentTheme.secondaryBodyFont)

                Button(action: {
                    Task {
                        // a failed send sets the model's error message
                        if await verifyModel.resend() == .sent {
                            snackbarManager.showSnackbar(message: String(localized: "Verification code sent."))
                        }
                    }
                }) {
                    HStack(spacing: KitSpace.s) {
                        Text("Resend code")
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .font(themeManager.currentTheme.secondaryBodyFont)

                        if verifyModel.isSending {
                            KitSpinner(isInline: true, color: themeManager.currentTheme.textColor)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(!verifyModel.resendEnabled)
            }

            if verifyModel.codeSent {
                Spacer().frame(height: KitSpace.s)

                UrInlineErrorText(message: verifyModel.sendErrorMessage)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func otpTextBox(_ index: Int) -> some View {
        ZStack {
            if verifyModel.otp.count > index {
                let charIndex = verifyModel.otp.index(verifyModel.otp.startIndex, offsetBy: index)
                Text(String(verifyModel.otp[charIndex]))
                    .font(themeManager.currentTheme.toolbarTitleFont)
            } else {
                Text(" ")
            }
        }
        .frame(width: 38, height: 38)
        .background {
            let isFocused = (isCodeFieldFocused && index == verifyModel.otp.count)

            RoundedRectangle(cornerRadius: KitRadius.small, style: .continuous)
                .stroke(
                    isFocused ? ThemePalette.accentMarkColor : themeManager.currentTheme.borderEmphasisColor,
                    lineWidth: isFocused ? 1 : 0.5
                )
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        }
        .frame(maxWidth: .infinity)
    }
}
