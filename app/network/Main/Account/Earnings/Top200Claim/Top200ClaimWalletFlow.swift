//
//  Top200ClaimWalletFlow.swift
//  URnetwork
//
//  The claim's wallet approval (sdk SnFleetClaimActionSignInWallet): the wallet
//  that holds the payout key signs the claim's message, through the shared
//  connector and its screens, as the payout consent does, under the sdk's
//  "fleet" purpose. The signature goes back to the claim, which sends it; this
//  flow sends nothing.
//

import Foundation
import URnetworkSdk

@MainActor
final class Top200ClaimWalletFlow: ObservableObject {

    let connector: BittensorWalletConnector

    /// the wallet's signature over the claim's message
    var onSigned: (String) -> Void = { _ in }

    // what the claim asks the wallet for
    private var message = ""
    private var coldkeySs58 = ""

    init(connector: BittensorWalletConnector? = nil) {
        let connector = connector ?? BittensorWalletConnector(
            // the message comes from the claim, never from a sign-in challenge
            fetchChallenge: { _ in
                throw BittensorWalletConnectorError.unsupported
            }
        )
        self.connector = connector
        connector.onProof = { [weak self] proof in
            await self?.signed(proof)
        }
        connector.onIgnoredReturn = { [weak connector] url in
            if Self.isRefusalOfUnknownPurpose(url) {
                connector?.showPageFailure()
            }
        }
    }

    /// Asks for a wallet to sign what the claim's snapshot holds.
    func begin(message: String, coldkeySs58: String) {
        self.message = message
        self.coldkeySs58 = coldkeySs58
        connector.presentChooser()
    }

    func chooseWallet(_ walletId: String) {
        connector.signFleetAuthorization(walletId: walletId, message: message, coldkeySs58: coldkeySs58)
    }

    /// The user backed out: the claim keeps asking.
    func cancel() {
        connector.cancel()
    }

    private func signed(_ proof: BittensorWalletProofInfo) {
        onSigned(proof.signature)
    }

    /// A wallet page that doesn't know this purpose refuses it without the
    /// session's token, so the session, rightly, doesn't end on it. The screen
    /// still says the page failed, rather than wait on it.
    static func isRefusalOfUnknownPurpose(_ url: URL) -> Bool {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in
            items.first { $0.name == name }?.value
        }
        return value("purpose") == SdkBittensorWalletPurposeFleet && value("errorCode") != nil && value("state") == nil
    }
}
