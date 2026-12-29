//
//  BittensorWalletConnector.swift
//  URnetwork
//
//  The app side of the SDK's Bittensor wallet-connect session
//  (sdk/bittensor_wallet.go). The SDK decides what is signed and whether a
//  wallet's answer is acceptable; this file only moves the user through it:
//  choose a wallet, fetch the challenge, then either open the ur.io bridge in
//  the browser (Talisman on macOS: the page drives the extension and returns
//  on urnetwork://bittensor-sign-message, the scheme this app already
//  registers) or show the manual form (iOS, and TAO.com everywhere: the
//  message to sign, the coldkey address and the pasted signature).
//
//  Supported wallets are Talisman, TAO.com and WalletConnect. Talisman and
//  TAO.com publish no mobile deep link, and TAO.com publishes no extension
//  api, so those combinations are manual. WalletConnect (Nova, Nightly and
//  other substrate WalletConnect wallets) opens the ur.io bridge on both
//  iOS and macOS: the page pairs (a QR, or "Open wallet" on the phone) with
//  this app's WalletConnect project id (Info.plist URWalletConnectProjectId)
//  and returns on the same redirect link.
//
//  The network payout consent signs the same way, over the server's own
//  message instead of a sign-in challenge (signNetworkConsent), and so does the
//  approval of a Top 200 spot's key, over the claim's (signFleetAuthorization).
//

import Foundation
import URnetworkSdk
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct BittensorWalletProofInfo: Equatable {
    let walletId: String
    let purpose: String
    let address: String
    let message: String
    let signature: String
}

enum BittensorWalletOutcome: Equatable {
    case proof(BittensorWalletProofInfo)
    /// the session refused the answer; code is a BittensorWalletError* value.
    /// For wallet_error from the bridge page, walletMessage is the page's text
    /// and bridgeCode its code for the failure (BittensorWalletBridgeError*,
    /// "" from a page before the codes)
    case failed(code: String, walletMessage: String, bridgeCode: String = "")
    /// not this flow's answer (another purpose, a stray or late return):
    /// leave the flow as it is
    case ignored
}

/// The SDK session, behind a protocol so the flow logic can be tested with a
/// scripted session.
protocol BittensorWalletSessioning: AnyObject {
    var walletId: String { get }
    var purpose: String { get }
    var transport: String { get }
    var message: String { get }
    func challengeArgs(expectedAddress: String) -> SdkAuthWalletChallengeArgs?
    func setChallenge(_ result: SdkAuthWalletChallengeResult, nowMillis: Int64) throws
    /// a consent session's challenge (SnNetworkConsentChallenge): its message
    /// verbatim, bound to its coldkey, until it expires
    func setNetworkConsentChallenge(_ result: SdkSnNetworkConsentChallengeResult, nowMillis: Int64) throws
    /// a fleet session's message (SnFleetClaimSnapshot WalletMessage)
    /// verbatim, bound to the coldkey it names
    func setFleetAuthorization(_ message: String, coldkeySs58: String, nowMillis: Int64) throws
    func setWalletConnectProjectId(_ projectId: String)
    func bridgeUrl() throws -> String
    func isReturn(_ uri: String) -> Bool
    func handleBridgeReturn(_ uri: String, nowMillis: Int64) -> BittensorWalletOutcome
    func handleSignature(address: String, signature: String, nowMillis: Int64) -> BittensorWalletOutcome
    func cancel()
}

enum BittensorWallet {

    /// the redirect link this app registers (URnetwork-Info.plist urnetwork)
    static let redirectLink = "urnetwork://bittensor-sign-message"

    static var platform: String {
        #if os(iOS)
        return SdkBittensorWalletPlatformIos
        #else
        return SdkBittensorWalletPlatformMacos
        #endif
    }

    /// the supported wallets, in display order
    static var walletIds: [String] {
        [SdkBittensorWalletTalisman, SdkBittensorWalletTaoCom, SdkBittensorWalletWalletConnect]
    }

    /// this app's WalletConnect Cloud project id (a public client identifier;
    /// Info.plist URWalletConnectProjectId, from vault/main/walletconnect.yml)
    static var walletConnectProjectId: String {
        (Bundle.main.object(forInfoDictionaryKey: "URWalletConnectProjectId") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// product names are not translated
    static func displayName(_ walletId: String) -> String {
        SdkBittensorWalletDisplayName(walletId)
    }

    static func transport(_ walletId: String, platform: String = BittensorWallet.platform) -> String {
        SdkBittensorWalletTransportFor(walletId, platform)
    }

    /// The server's code for a well-formed signature that does not verify for
    /// the entered address: sign-in, network create, add-auth (sdk
    /// WalletAuthErrorCodeSignatureMismatch) and POST /sn/wallet (sdk
    /// SnErrorCodeSignatureMismatch) refuse it with this code.
    static let signatureMismatchCode = "signature_mismatch"

    /// The line for a signature pasted from `walletId` that the server refused
    /// as not from the entered address: the user signed with another account
    /// in the wallet (the server cannot say which). Only a manual wallet
    /// pastes, so nil for a browser-bridge wallet (it signed with the account
    /// it returned) and for none: the error then reads as before.
    static func signatureMismatchText(walletId: String?, platform: String = BittensorWallet.platform) -> String? {
        guard let walletId, transport(walletId, platform: platform) == SdkBittensorWalletTransportManual else {
            return nil
        }
        let walletName = displayName(walletId)
        return String(localized: "This signature isn't from the address you entered. In \(walletName), sign the message with that address, then paste the signature again.")
    }

    /// Opens the bridge page in the default browser (the one with the
    /// extension).
    @MainActor
    static func openInBrowser(_ url: URL) -> Bool {
        #if canImport(UIKit)
        UIApplication.shared.open(url)
        return true
        #elseif canImport(AppKit)
        return NSWorkspace.shared.open(url)
        #else
        return false
        #endif
    }

    static func makeSession(walletId: String, platform: String, purpose: String, redirectLink: String) throws -> BittensorWalletSessioning {
        var error: NSError?
        guard let session = SdkNewBittensorWalletSession(walletId, platform, purpose, redirectLink, &error) else {
            throw error ?? BittensorWalletConnectorError.unsupported
        }
        return SdkBittensorWalletSessionAdapter(session)
    }

    /// Codes that mean "not this flow's answer": the flow stays as it is.
    static let ignoredCodes: Set<String> = [
        SdkBittensorWalletErrorNotReturn,
        SdkBittensorWalletErrorPurposeMismatch,
        SdkBittensorWalletErrorNotAwaiting,
        // a return naming another wallet than this session's
        SdkBittensorWalletErrorUnsupportedWallet,
    ]

    static func outcome(proof: BittensorWalletProofInfo?, errorCode: String, errorMessage: String, bridgeErrorCode: String = "") -> BittensorWalletOutcome {
        if let proof, errorCode.isEmpty {
            return .proof(proof)
        }
        if ignoredCodes.contains(errorCode) {
            return .ignored
        }
        return .failed(code: errorCode, walletMessage: errorMessage, bridgeCode: bridgeErrorCode)
    }

    /// The user-facing text of a refusal. A wallet_error from the bridge page
    /// reads in this app's words for the page's code when the app knows it,
    /// else in the page's own text. walletId names the wallet in the texts
    /// that take it.
    static func errorText(code: String, walletMessage: String, bridgeCode: String = "", walletId: String = "") -> String {
        switch code {
        case SdkBittensorWalletErrorInvalidSignature:
            return String(localized: "That is not a valid signature. Paste the full 0x signature from your wallet.")
        case SdkBittensorWalletErrorExpired:
            return String(localized: "This request expired. Start again to get a new message to sign.")
        case SdkBittensorWalletErrorMessageMismatch:
            return String(localized: "The wallet signed a different request. Start again.")
        case SdkBittensorWalletErrorAddressMismatch:
            return String(localized: "The wallet that signed is not the address you entered.")
        case SdkBittensorWalletErrorInvalidAddress:
            return String(localized: "That is not a valid Bittensor address.")
        case SdkBittensorWalletErrorWallet:
            if let text = bridgeErrorText(bridgeCode, walletName: displayName(walletId)) {
                return text
            }
            // the bridge page's own text (the wallet's rejection)
            return walletMessage.isEmpty
                ? String(localized: "There was an error connecting your wallet.")
                : walletMessage
        default:
            return String(localized: "There was an error connecting your wallet.")
        }
    }

    /// This app's words for the bridge page's code for a failure (sdk
    /// BittensorWalletBridgeError*), nil for a code it does not know.
    static func bridgeErrorText(_ bridgeCode: String, walletName: String) -> String? {
        switch bridgeCode {
        case SdkBittensorWalletBridgeErrorAddressNotInWallet:
            return String(localized: "Your \(walletName) wallet doesn't have the address you entered. Add or connect that account in the wallet, or enter an address it has.")
        case SdkBittensorWalletBridgeErrorAddressMismatch:
            return String(localized: "The wallet that signed is not the address you entered.")
        case SdkBittensorWalletBridgeErrorExtensionNotFound:
            return String(localized: "The \(walletName) extension was not found in this browser. Install it, then try again.")
        case SdkBittensorWalletBridgeErrorNoAccount:
            return String(localized: "Your \(walletName) wallet has no account to sign with. Add or connect an account in the wallet, then try again.")
        case SdkBittensorWalletBridgeErrorExtensionNotAuthorized:
            return String(localized: "\(walletName) hasn't allowed ur.io to use your Bittensor account yet. Approve the connection request in the wallet, or allow ur.io under Connected Sites in its settings, then try again.")
        case SdkBittensorWalletBridgeErrorUserRejected:
            return String(localized: "The request was declined in your wallet. Start again and approve it to continue.")
        case SdkBittensorWalletBridgeErrorWalletConnectExpired:
            return String(localized: "The WalletConnect request expired before the wallet answered. Start again.")
        case SdkBittensorWalletBridgeErrorWalletConnectUnavailable:
            return String(localized: "WalletConnect is not available right now. Try again later, or enter your address manually.")
        default:
            return nil
        }
    }
}

enum BittensorWalletConnectorError: Error {
    case unsupported
}

final class SdkBittensorWalletSessionAdapter: BittensorWalletSessioning {

    private let session: SdkBittensorWalletSession

    init(_ session: SdkBittensorWalletSession) {
        self.session = session
    }

    var walletId: String { session.walletId() }
    var purpose: String { session.purpose() }
    var transport: String { session.transport() }
    var message: String { session.message() }

    func challengeArgs(expectedAddress: String) -> SdkAuthWalletChallengeArgs? {
        session.challengeArgs(expectedAddress)
    }

    func setChallenge(_ result: SdkAuthWalletChallengeResult, nowMillis: Int64) throws {
        try session.setChallenge(result, nowMillis: nowMillis)
    }

    func setNetworkConsentChallenge(_ result: SdkSnNetworkConsentChallengeResult, nowMillis: Int64) throws {
        try session.setNetworkConsentChallenge(result, nowMillis: nowMillis)
    }

    func setFleetAuthorization(_ message: String, coldkeySs58: String, nowMillis: Int64) throws {
        try session.setFleetAuthorization(message, coldkeySs58: coldkeySs58, nowMillis: nowMillis)
    }

    func setWalletConnectProjectId(_ projectId: String) {
        session.setWalletConnectProjectId(projectId)
    }

    func bridgeUrl() throws -> String {
        var error: NSError?
        let url = session.bridgeUrl(&error)
        if let error {
            throw error
        }
        return url
    }

    func isReturn(_ uri: String) -> Bool {
        session.isReturn(uri)
    }

    func handleBridgeReturn(_ uri: String, nowMillis: Int64) -> BittensorWalletOutcome {
        Self.outcome(session.handleBridgeReturn(uri, nowMillis: nowMillis))
    }

    func handleSignature(address: String, signature: String, nowMillis: Int64) -> BittensorWalletOutcome {
        Self.outcome(session.handleSignature(address, signature: signature, nowMillis: nowMillis))
    }

    func cancel() {
        session.cancel()
    }

    private static func outcome(_ result: SdkBittensorWalletResult?) -> BittensorWalletOutcome {
        guard let result else {
            return .failed(code: "", walletMessage: "")
        }
        let proof = result.proof.map {
            BittensorWalletProofInfo(
                walletId: $0.walletId,
                purpose: $0.purpose,
                address: $0.address,
                message: $0.message,
                signature: $0.signature
            )
        }
        return BittensorWallet.outcome(
            proof: proof,
            errorCode: result.errorCode,
            errorMessage: result.errorMessage,
            bridgeErrorCode: result.bridgeErrorCode
        )
    }
}

/// One wallet proof at a time, for one screen. The screen shows the chooser,
/// the manual form or the "continue in your browser" state from `stage`, and
/// receives the proof through `onProof`.
@MainActor
final class BittensorWalletConnector: ObservableObject {

    enum Stage: Equatable {
        case idle
        case choosing
        case requestingChallenge(walletId: String)
        /// the manual form: sign `message` elsewhere, paste address + signature
        case manualSignature(walletId: String, message: String)
        /// the bridge is open in the browser
        case awaitingBrowser(walletId: String)
        case failed(String)
    }

    @Published private(set) var stage: Stage = .idle
    @Published var manualAddress: String = ""
    @Published var manualSignature: String = ""
    /// the address was given before signing (bound into the challenge)
    @Published private(set) var addressLocked = false
    @Published private(set) var manualError: String?

    /// awaited, so a caller (and a test) sees the whole hand-off finish
    var onProof: (BittensorWalletProofInfo) async -> Void = { _ in }
    /// the session refused the wallet's answer with this code
    /// (BittensorWalletError*), after the stage shows the refusal: a flow
    /// with words of its own for a refusal reads it here
    var onRefusal: (String) -> Void = { _ in }
    /// a hand-back on this session's link that isn't its answer: the session
    /// goes on waiting, whatever the flow makes of it
    var onIgnoredReturn: (URL) -> Void = { _ in }

    /// the platform column of the SDK's transport table (the refusal words
    /// read it too)
    let platform: String
    private let redirectLink: String
    private let makeSession: (_ walletId: String, _ platform: String, _ purpose: String, _ redirectLink: String) throws -> BittensorWalletSessioning
    private let fetchChallenge: (SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult
    private let openUrl: @MainActor (URL) -> Bool
    private let now: () -> Int64
    private let walletConnectProjectId: String

    private var session: BittensorWalletSessioning?
    private(set) var lastWalletId: String?

    init(
        platform: String = BittensorWallet.platform,
        redirectLink: String = BittensorWallet.redirectLink,
        makeSession: @escaping (_ walletId: String, _ platform: String, _ purpose: String, _ redirectLink: String) throws -> BittensorWalletSessioning = BittensorWallet.makeSession,
        fetchChallenge: @escaping (SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult,
        openUrl: @escaping @MainActor (URL) -> Bool = BittensorWallet.openInBrowser,
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        walletConnectProjectId: String = BittensorWallet.walletConnectProjectId
    ) {
        self.walletConnectProjectId = walletConnectProjectId
        self.platform = platform
        self.redirectLink = redirectLink
        self.makeSession = makeSession
        self.fetchChallenge = fetchChallenge
        self.openUrl = openUrl
        self.now = now
    }

    var isActive: Bool {
        stage != .idle
    }

    func presentChooser() {
        cancelSession()
        manualError = nil
        stage = .choosing
    }

    /// Starts a proof with the chosen wallet. A non-empty expectedAddress
    /// binds the challenge to it and pre-fills (and locks) the manual form.
    func choose(walletId: String, purpose: String, expectedAddress: String = "", isCurrent: @escaping () -> Bool = { true }) async {
        guard isCurrent() else { return }
        guard let session = openSession(walletId: walletId, purpose: purpose, expectedAddress: expectedAddress) else {
            return
        }
        do {
            guard let args = session.challengeArgs(expectedAddress: expectedAddress) else {
                throw BittensorWalletConnectorError.unsupported
            }
            let result = try await fetchChallenge(args)
            // abandoned while the challenge was in flight
            guard self.session === session, isCurrent() else {
                return
            }
            try session.setChallenge(result, nowMillis: now())
        } catch {
            guard self.session === session, isCurrent() else {
                return
            }
            stage = .failed(BittensorWallet.errorText(code: "", walletMessage: ""))
            return
        }
        handOff(session, walletId: walletId)
    }

    /// Signs a network payout consent with the chosen wallet. The session
    /// takes the server-issued challenge (SnNetworkConsentChallenge) as it
    /// is, bound to its coldkey: the wallet signs exactly its message, and
    /// the proof carries that message unchanged.
    func signNetworkConsent(walletId: String, challenge: SdkSnNetworkConsentChallengeResult) {
        guard let session = openSession(walletId: walletId, purpose: SdkBittensorWalletPurposeConsent, expectedAddress: challenge.coldkeySs58) else {
            return
        }
        do {
            try session.setNetworkConsentChallenge(challenge, nowMillis: now())
        } catch {
            stage = .failed(BittensorWallet.errorText(code: "", walletMessage: ""))
            return
        }
        handOff(session, walletId: walletId)
    }

    /// Signs the approval of a Top 200 spot's key with the chosen wallet. The
    /// session takes the claim's message as it is, bound to the payout coldkey.
    func signFleetAuthorization(walletId: String, message: String, coldkeySs58: String) {
        guard let session = openSession(walletId: walletId, purpose: SdkBittensorWalletPurposeFleet, expectedAddress: coldkeySs58) else {
            return
        }
        do {
            try session.setFleetAuthorization(message, coldkeySs58: coldkeySs58, nowMillis: now())
        } catch {
            stage = .failed(BittensorWallet.errorText(code: "", walletMessage: ""))
            return
        }
        handOff(session, walletId: walletId)
    }

    /// Says the wallet page failed, while its session still waits: its real
    /// answer, if one comes, is taken.
    func showPageFailure() {
        guard case .awaitingBrowser = stage else {
            return
        }
        stage = .failed(BittensorWallet.errorText(code: SdkBittensorWalletErrorWallet, walletMessage: ""))
    }

    /// A new session for the chosen wallet; nil, with the failure shown,
    /// when the SDK has none for it.
    private func openSession(walletId: String, purpose: String, expectedAddress: String) -> BittensorWalletSessioning? {
        cancelSession()
        lastWalletId = walletId
        manualError = nil
        manualSignature = ""
        manualAddress = expectedAddress
        addressLocked = !expectedAddress.isEmpty
        stage = .requestingChallenge(walletId: walletId)

        let session: BittensorWalletSessioning
        do {
            session = try makeSession(walletId, platform, purpose, redirectLink)
        } catch {
            stage = .failed(BittensorWallet.errorText(code: "", walletMessage: ""))
            return nil
        }
        self.session = session
        if walletId == SdkBittensorWalletWalletConnect {
            session.setWalletConnectProjectId(walletConnectProjectId)
        }
        return session
    }

    /// The session has its challenge: the bridge page in the browser, or the
    /// manual form.
    private func handOff(_ session: BittensorWalletSessioning, walletId: String) {
        if session.transport == SdkBittensorWalletTransportBrowserBridge {
            guard let bridgeUrl = try? session.bridgeUrl(), let url = URL(string: bridgeUrl), openUrl(url) else {
                stage = .failed(BittensorWallet.errorText(code: "", walletMessage: ""))
                return
            }
            stage = .awaitingBrowser(walletId: walletId)
        } else {
            stage = .manualSignature(walletId: walletId, message: session.message)
        }
    }

    /// The manual form's Continue. A refusal stays on the form with the
    /// reason, except an expired challenge, which needs a new one.
    func submitManual() async {
        await captureManualSubmission()?()
    }

    func captureManualSubmission() -> (@MainActor () async -> Void)? {
        guard let session, case .manualSignature = stage else {
            return nil
        }
        let address = manualAddress
        let signature = manualSignature
        return { [weak self] in
            guard let self, self.session === session else { return }
            await self.submitManual(session: session, address: address, signature: signature)
        }
    }

    private func submitManual(session: BittensorWalletSessioning, address: String, signature: String) async {
        switch session.handleSignature(address: address, signature: signature, nowMillis: now()) {
        case .proof(let proof):
            await finish(proof)
        case .failed(let code, let walletMessage, _):
            if code == SdkBittensorWalletErrorExpired {
                stage = .failed(BittensorWallet.errorText(code: code, walletMessage: walletMessage))
            } else {
                manualError = BittensorWallet.errorText(code: code, walletMessage: walletMessage)
            }
            onRefusal(code)
        case .ignored:
            break
        }
    }

    /// Whether an incoming url is a bridge hand-back on this connector's
    /// redirect link while a session is open (route it to
    /// handleBridgeReturn, not to another handler).
    func isBridgeReturn(_ url: URL) -> Bool {
        session?.isReturn(url.absoluteString) ?? false
    }

    /// A bridge hand-back. One for another flow (purpose), a stray or a late
    /// one is ignored, and so is any for a manual session: it never opened
    /// the bridge, so the link came from another app or page.
    func handleBridgeReturn(_ url: URL) async {
        await captureBridgeReturn(url)?()
    }

    /// Capture at URL ingress. A queued return cannot use a replacement
    /// session (or its new onProof handler) when its Task eventually runs.
    func captureBridgeReturn(_ url: URL) -> (@MainActor () async -> Void)? {
        guard let session, session.transport == SdkBittensorWalletTransportBrowserBridge, session.isReturn(url.absoluteString) else {
            return nil
        }
        return { [weak self] in
            guard let self, self.session === session else { return }
            await self.handleBridgeReturn(url, session: session)
        }
    }

    private func handleBridgeReturn(_ url: URL, session: BittensorWalletSessioning) async {
        switch session.handleBridgeReturn(url.absoluteString, nowMillis: now()) {
        case .proof(let proof):
            await finish(proof)
        case .failed(let code, let walletMessage, let bridgeCode):
            stage = .failed(BittensorWallet.errorText(
                code: code,
                walletMessage: walletMessage,
                bridgeCode: bridgeCode,
                walletId: session.walletId
            ))
            onRefusal(code)
        case .ignored:
            onIgnoredReturn(url)
        }
    }

    func cancel() {
        cancelSession()
        stage = .idle
        manualError = nil
    }

    private func finish(_ proof: BittensorWalletProofInfo) async {
        session = nil
        stage = .idle
        manualError = nil
        await onProof(proof)
    }

    private func cancelSession() {
        session?.cancel()
        session = nil
    }
}
