//
//  FillViewController.swift
//  URnetworkFill
//
//  Burner as the system's AutoFill provider, on iPhone, iPad and Mac: the
//  passwords, passkeys, one-time codes and addresses that fill in other apps
//  and in Safari. The system starts this process above a form and ends it
//  after.
//
//  Each request that shows or fills something asks the person to unlock first,
//  once, however lately they did for another. So nothing is ever filled
//  without the page. The one thing done unseen is to keep a password that the
//  person has just told the system to save, which reads nothing.
//
//  No Sidecar and no network is here. The app left a sealed copy of the logins
//  in the folder both share (FillShared), and what is saved here waits in it,
//  sealed, for the app. Nothing here logs.
//

import AuthenticationServices
import CryptoKit
import SwiftUI
import URnetworkFillSdk

@objc(FillViewController)
final class FillViewController: ASCredentialProviderViewController {
    private var page: FillPage?
    private var isOnScreen = false

    // MARK: a login for a site

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        open(FillkitRequestLogins, serviceIdentifiers)
    }

    @available(iOS 17.0, macOS 14.0, *)
    override func prepareCredentialList(
        for serviceIdentifiers: [ASCredentialServiceIdentifier],
        requestParameters: ASPasskeyCredentialRequestParameters
    ) {
        open(FillkitRequestLogins, serviceIdentifiers, site: requestParameters.relyingPartyIdentifier) { request in
            request.setPasskey(
                requestParameters.relyingPartyIdentifier, clientDataHash: requestParameters.clientDataHash
            )
            requestParameters.allowedCredentials.forEach { request.allowPasskey($0) }
        }
    }

    @available(iOS 18.0, macOS 15.0, *)
    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        open(FillkitRequestCodes, serviceIdentifiers)
    }

    // MARK: one that the person chose above the keyboard

    override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
        fail(.userInteractionRequired)
    }

    @available(iOS 17.0, macOS 14.0, *)
    override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
        fail(.userInteractionRequired)
    }

    override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
        open(FillkitRequestLogin, [credentialIdentity.serviceIdentifier]) { request in
            request.setLogin(credentialIdentity.recordIdentifier, fillId: FillkitFillPassword)
        }
    }

    @available(iOS 17.0, macOS 14.0, *)
    override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
        let identity = credentialRequest.credentialIdentity
        if let passkey = credentialRequest as? ASPasskeyCredentialRequest,
           let identity = identity as? ASPasskeyCredentialIdentity {
            open(FillkitRequestLogin, [], site: identity.relyingPartyIdentifier) { request in
                request.setLogin(identity.recordIdentifier, fillId: FillkitFillPasskey)
                request.setPasskey(identity.relyingPartyIdentifier, clientDataHash: passkey.clientDataHash)
                request.allowPasskey(identity.credentialID)
            }
            return
        }
        var fillId = FillkitFillPassword
        if #available(iOS 18.0, macOS 15.0, *), credentialRequest.type == .oneTimeCode {
            fillId = FillkitFillCode
        }
        open(FillkitRequestLogin, [identity.serviceIdentifier]) { request in
            request.setLogin(identity.recordIdentifier, fillId: fillId)
        }
    }

    // MARK: a new passkey

    @available(iOS 17.0, macOS 14.0, *)
    override func prepareInterface(forPasskeyRegistration registrationRequest: any ASCredentialRequest) {
        guard let passkey = registrationRequest as? ASPasskeyCredentialRequest,
              let identity = registrationRequest.credentialIdentity as? ASPasskeyCredentialIdentity else {
            fail(.failed)
            return
        }
        open(FillkitRequestPasskey, [], site: identity.relyingPartyIdentifier) { request in
            request.setPasskey(identity.relyingPartyIdentifier, clientDataHash: passkey.clientDataHash)
            request.setPasskeyUser(identity.userHandle, userName: identity.userName)
            passkey.supportedAlgorithms.forEach { request.addAlgorithm($0.rawValue) }
            if #available(iOS 18.0, macOS 15.0, *) {
                passkey.excludedCredentials?.forEach { request.excludePasskey($0.credentialID) }
            }
        }
    }

    // MARK: an address for any field, and the system's switch

    #if os(iOS)
    @available(iOS 18.0, *)
    override func prepareInterfaceForUserChoosingTextToInsert() {
        open(FillkitRequestText, [])
    }
    #endif

    override func prepareInterfaceForExtensionConfiguration() {
        open(FillkitRequestSetup, [])
    }

    // MARK: a password that the system keeps or makes with Burner

    #if os(iOS)
    @available(iOS 26.2, *)
    override func performWithoutUserInteractionIfPossible(savePasswordRequest: ASSavePasswordRequest) {
        // the person closed the form without a word about it: they are asked
        guard savePasswordRequest.event != .formDidDisappear else {
            fail(.userInteractionRequired)
            return
        }
        // they said "save", or let the system fill the password it made. It is
        // kept, and one form's is one login, however often it comes
        let page = makePage(FillkitRequestSave, [savePasswordRequest.serviceIdentifier], site: "") {
            Self.fill($0, savePasswordRequest)
        }
        page.needsPerson = { [weak self] in self?.fail(.userInteractionRequired) }
        self.page = page
        page.start(isConfirmed: true)
    }

    @available(iOS 26.2, *)
    override func prepareInterface(for savePasswordRequest: ASSavePasswordRequest) {
        open(FillkitRequestSave, [savePasswordRequest.serviceIdentifier]) { Self.fill($0, savePasswordRequest) }
    }

    @available(iOS 26.2, *)
    private static func fill(_ request: FillkitRequest, _ asked: ASSavePasswordRequest) {
        request.setSaved(asked.credential.user, password: asked.credential.password, title: asked.title)
        request.setSaveId(saveId(asked.sessionID))
    }

    /// A form's id as 16 bytes: a UUID's own, or the start of a digest.
    private static func saveId(_ sessionId: String) -> Data {
        if let id = UUID(uuidString: sessionId) {
            return withUnsafeBytes(of: id.uuid) { Data($0) }
        }
        return Data(SHA256.hash(data: Data(sessionId.utf8)).prefix(16))
    }

    @available(iOS 26.2, *)
    override func performWithoutUserInteraction(generatePasswordsRequest: ASGeneratePasswordsRequest) {
        let rules = generatePasswordsRequest.passwordFieldPasswordRules
            ?? generatePasswordsRequest.confirmPasswordFieldPasswordRules
            ?? generatePasswordsRequest.passwordRulesFromQuirks
        let password = FillkitMakePassword(rules ?? "")
        guard !password.isEmpty else {
            fail(.failed)
            return
        }
        extensionContext.completeGeneratePasswordRequest(
            results: [ASGeneratedPassword(kind: .strong, value: password)], completionHandler: nil
        )
    }
    #endif

    // MARK: the page

    private func open(
        _ kindId: String, _ services: [ASCredentialServiceIdentifier], site: String = "",
        _ fill: (FillkitRequest) -> Void = { _ in }
    ) {
        let page = makePage(kindId, services, site: site, fill)
        self.page = page
        show(page)
        if isOnScreen {
            page.start()
        }
    }

    /// `site` is a passkey's, and otherwise read off `services`.
    private func makePage(
        _ kindId: String, _ services: [ASCredentialServiceIdentifier], site: String,
        _ fill: (FillkitRequest) -> Void
    ) -> FillPage {
        // it is nil only where the library could not make an object at all
        let request = FillkitNewRequest(kindId) ?? FillkitRequest()
        services.forEach { Self.add($0, to: request) }
        fill(request)
        let site = site.isEmpty ? Self.site(services) : site
        return FillPage(kindId: kindId, request: request, site: site) { [weak self] outcome in
            self?.answer(outcome, to: kindId)
        }
    }

    private static func add(_ service: ASCredentialServiceIdentifier, to request: FillkitRequest) {
        if #available(iOS 26.2, macOS 26.2, *), service.type == .app {
            request.addService(FillkitServiceApp, value: service.identifier)
            request.setAppName(service.displayName)
            return
        }
        switch service.type {
        case .URL: request.addService(FillkitServiceUrl, value: service.identifier)
        case .domain: request.addService(FillkitServiceDomain, value: service.identifier)
        default: break
        }
    }

    /// The host that the prompt names, "" for none.
    private static func site(_ services: [ASCredentialServiceIdentifier]) -> String {
        guard let service = services.first else { return "" }
        switch service.type {
        case .URL: return URL(string: service.identifier)?.host ?? ""
        case .domain: return service.identifier
        default: return ""
        }
    }

    private func show(_ page: FillPage) {
        let content = FillPageView(page: page)
        #if os(iOS)
        let hosting = UIHostingController(rootView: content)
        #else
        let hosting = NSHostingController(rootView: content)
        #endif
        children.forEach { child in
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        #if os(iOS)
        hosting.didMove(toParent: self)
        #endif
    }

    #if os(iOS)
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared()
    }
    #else
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 520))
        preferredContentSize = view.frame.size
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        appeared()
    }
    #endif

    /// The unlock's prompt stands over the page, so it waits for one.
    private func appeared() {
        isOnScreen = true
        page?.start()
    }

    // MARK: the answer to the system

    private func answer(_ outcome: FillkitOutcome, to kindId: String) {
        page = nil
        guard kindId != FillkitRequestSetup else {
            extensionContext.completeExtensionConfigurationRequest()
            return
        }
        switch outcome.kindId {
        case FillkitOutcomePassword:
            extensionContext.completeRequest(
                withSelectedCredential: ASPasswordCredential(user: outcome.username, password: outcome.password),
                completionHandler: nil
            )
        case FillkitOutcomeSaved:
            #if os(iOS)
            if #available(iOS 26.2, *) {
                extensionContext.completeSavePasswordRequest(completionHandler: nil)
                return
            }
            #endif
            fail(.failed)
        case FillkitOutcomeText:
            #if os(iOS)
            if #available(iOS 18.0, *) {
                extensionContext.completeRequest(withTextToInsert: outcome.text, completionHandler: nil)
                return
            }
            #endif
            fail(.failed)
        case FillkitOutcomeCode:
            guard #available(iOS 18.0, macOS 15.0, *) else {
                fail(.failed)
                return
            }
            extensionContext.completeOneTimeCodeRequest(
                using: ASOneTimeCodeCredential(code: outcome.code), completionHandler: nil
            )
        case FillkitOutcomePasskey, FillkitOutcomeRegistered:
            guard #available(iOS 17.0, macOS 14.0, *) else {
                fail(.failed)
                return
            }
            answerPasskey(outcome)
        default:
            fail(Self.code(outcome.reasonId))
        }
    }

    @available(iOS 17.0, macOS 14.0, *)
    private func answerPasskey(_ outcome: FillkitOutcome) {
        guard let passkeyId = outcome.passkeyId, let clientDataHash = outcome.clientDataHash else {
            fail(.failed)
            return
        }
        if outcome.kindId == FillkitOutcomeRegistered, let attestation = outcome.attestationObject {
            extensionContext.completeRegistrationRequest(
                using: ASPasskeyRegistrationCredential(
                    relyingParty: outcome.rpId, clientDataHash: clientDataHash,
                    credentialID: passkeyId, attestationObject: attestation
                ),
                completionHandler: nil
            )
        } else if let userHandle = outcome.userHandle, let signature = outcome.signature,
                  let authenticatorData = outcome.authenticatorData {
            extensionContext.completeAssertionRequest(
                using: ASPasskeyAssertionCredential(
                    userHandle: userHandle, relyingParty: outcome.rpId, signature: signature,
                    clientDataHash: clientDataHash, authenticatorData: authenticatorData, credentialID: passkeyId
                ),
                completionHandler: nil
            )
        } else {
            fail(.failed)
        }
    }

    private static func code(_ reasonId: String) -> ASExtensionError.Code {
        switch reasonId {
        case FillkitCancelPerson: return .userCanceled
        case FillkitCancelNotFound: return .credentialIdentityNotFound
        case FillkitCancelExcluded:
            if #available(iOS 18.0, macOS 15.0, *) {
                return .matchedExcludedCredential
            }
            return .failed
        default: return .failed
        }
    }

    private func fail(_ code: ASExtensionError.Code) {
        extensionContext.cancelRequest(withError: ASExtensionError(code))
    }
}
