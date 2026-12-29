//
//  Top200ClaimWalletFlowTests.swift
//  networkTests
//
//  The Top 200 claim's wallet approval around the shared connector: the wallet
//  signs the claim's own message for its coldkey, the signature goes back to the
//  claim, and a wallet page that doesn't know the request says so without ending
//  the session. The spot key's store, the notification, the conversion and the
//  words run natively (test-top200-claim-convert_test.go), and the session's own
//  checks in the sdk. Synthetic values only.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// A fleet session with the bridge open: it takes the claim's message as it is,
/// and answers each return with `outcome`.
private final class ScriptedFleetSession: BittensorWalletSessioning {

    let walletId: String
    let purpose: String
    let transport = SdkBittensorWalletTransportBrowserBridge
    private(set) var message = ""
    private(set) var coldkeySs58 = ""
    private(set) var cancelled = false
    var outcome: BittensorWalletOutcome = .ignored

    init(walletId: String, purpose: String) {
        self.walletId = walletId
        self.purpose = purpose
    }

    func challengeArgs(expectedAddress: String) -> SdkAuthWalletChallengeArgs? {
        nil
    }

    func setChallenge(_ result: SdkAuthWalletChallengeResult, nowMillis: Int64) throws {
        throw BittensorWalletConnectorError.unsupported
    }

    func setNetworkConsentChallenge(_ result: SdkSnNetworkConsentChallengeResult, nowMillis: Int64) throws {
        throw BittensorWalletConnectorError.unsupported
    }

    func setFleetAuthorization(_ message: String, coldkeySs58: String, nowMillis: Int64) throws {
        self.message = message
        self.coldkeySs58 = coldkeySs58
    }

    func setWalletConnectProjectId(_ projectId: String) {}

    func bridgeUrl() throws -> String {
        "https://ur.io/wallet-connect?provider=bittensor&purpose=\(purpose)"
    }

    func isReturn(_ uri: String) -> Bool {
        !cancelled && uri.hasPrefix(BittensorWallet.redirectLink)
    }

    func handleBridgeReturn(_ uri: String, nowMillis: Int64) -> BittensorWalletOutcome {
        outcome
    }

    func handleSignature(address: String, signature: String, nowMillis: Int64) -> BittensorWalletOutcome {
        outcome
    }

    func cancel() {
        cancelled = true
    }
}

@MainActor
struct Top200ClaimWalletFlowTests {

    private final class Recorder {
        var sessions: [ScriptedFleetSession] = []
        var signatures: [String] = []
    }

    private func makeFlow(_ recorder: Recorder) -> Top200ClaimWalletFlow {
        let flow = Top200ClaimWalletFlow(connector: BittensorWalletConnector(
            platform: SdkBittensorWalletPlatformMacos,
            makeSession: { walletId, _, purpose, _ in
                let session = ScriptedFleetSession(walletId: walletId, purpose: purpose)
                recorder.sessions.append(session)
                return session
            },
            fetchChallenge: { _ in
                throw BittensorWalletConnectorError.unsupported
            },
            openUrl: { _ in true },
            now: { 1_000_000 },
            walletConnectProjectId: ""
        ))
        flow.onSigned = { recorder.signatures.append($0) }
        return flow
    }

    private func back(_ query: String) throws -> URL {
        try #require(URL(string: "\(BittensorWallet.redirectLink)?\(query)"))
    }

    @Test func theWalletSignsTheClaimsMessage() async throws {
        let recorder = Recorder()
        let flow = makeFlow(recorder)
        flow.begin(message: "synthetic message", coldkeySs58: "synthetic-coldkey")
        #expect(flow.connector.stage == .choosing)
        flow.chooseWallet(SdkBittensorWalletTalisman)
        let session = try #require(recorder.sessions.first)
        #expect(session.purpose == SdkBittensorWalletPurposeFleet)
        #expect(session.message == "synthetic message")
        #expect(session.coldkeySs58 == "synthetic-coldkey")

        session.outcome = .proof(BittensorWalletProofInfo(
            walletId: session.walletId,
            purpose: session.purpose,
            address: "synthetic-coldkey",
            message: session.message,
            signature: "synthetic-signature"
        ))
        await flow.connector.handleBridgeReturn(try back("purpose=fleet&state=synthetic"))
        #expect(recorder.signatures == ["synthetic-signature"])
        #expect(flow.connector.stage == .idle)
    }

    // the page refuses a purpose it doesn't know without the session's token, so
    // the session goes on waiting while the screen says the page failed
    @Test func anOlderWalletPageSaysItFailed() async throws {
        let recorder = Recorder()
        let flow = makeFlow(recorder)
        flow.begin(message: "synthetic message", coldkeySs58: "synthetic-coldkey")
        flow.chooseWallet(SdkBittensorWalletTalisman)
        let session = try #require(recorder.sessions.first)

        // a stray return changes nothing
        await flow.connector.handleBridgeReturn(try back("purpose=fleet&state=another&errorCode=synthetic"))
        await flow.connector.handleBridgeReturn(try back("purpose=login&errorCode=synthetic"))
        #expect(flow.connector.stage == .awaitingBrowser(walletId: SdkBittensorWalletTalisman))

        await flow.connector.handleBridgeReturn(try back("errorCode=invalid_request&purpose=fleet"))
        guard case .failed(let text) = flow.connector.stage else {
            Issue.record("the screen still waits on the page")
            return
        }
        #expect(!text.isEmpty)
        #expect(!session.cancelled)
        #expect(recorder.signatures.isEmpty)
    }

    @Test func backingOutEndsTheSession() throws {
        let recorder = Recorder()
        let flow = makeFlow(recorder)
        flow.begin(message: "synthetic message", coldkeySs58: "synthetic-coldkey")
        flow.chooseWallet(SdkBittensorWalletTalisman)
        flow.cancel()
        #expect(try #require(recorder.sessions.first).cancelled)
        #expect(flow.connector.stage == .idle)
        #expect(recorder.signatures.isEmpty)
    }
}
