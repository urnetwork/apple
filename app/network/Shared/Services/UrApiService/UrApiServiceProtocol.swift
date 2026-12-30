//
//  UrApiServiceProtocol.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 7/5/25.
//

import Foundation
import URnetworkSdk

protocol UrApiServiceProtocol {
    
    /**
     * Leaderboard
     */
    func setNetworkRankingPublic(_ isPublic: Bool) async throws -> Void
    func getLeaderboardRanking() async throws -> SdkGetNetworkRankingResult
    
    /**
     * Feedback
     */
    func sendFeedback(feedback: String, starCount: Int, emailReason: String) async throws -> SdkFeedbackSendResult
    
    /**
     * Provider list: the sdk's location browse, opened on the api (no device).
     * The caller owns it and closes it.
     */
    func openLocationsViewController() -> SdkLocationsViewController?
    
    /**
     * The sign-up form's referral code field: the sdk's ReferralCodeEntry on
     * the api, which checks codes through it. The caller owns it and closes it.
     */
    func newReferralCodeEntry() -> SdkReferralCodeEntry?
    
    /**
     * Authentication. A sign-in, code sign-in or verification the account's
     * cap of active sessions refuses throws SessionLimitReachedError, a
     * network create NetworkCreateError.sessionLimitReached.
     */
    func authLogin(_ args: SdkAuthLoginArgs) async throws -> AuthLoginResult
    func createNetwork(_ args: SdkNetworkCreateArgs) async throws -> LoginNetworkResult
    /// The sign-up whose outcome is still unknown and that the sdk resumes for
    /// the same request (its api_sign_up_resume.go): the recovery phrase one,
    /// which waits across a restart, or the other, which waits in this process
    /// alone. nil for none.
    func pendingSignUp(seedphrase: Bool) -> SdkPendingSignUp?
    func createAuthCode() async throws -> SdkAuthCodeCreateResult
    func authCodeLogin(_ args: SdkAuthCodeLoginArgs) async throws -> SdkAuthCodeLoginResult
    func authWalletChallenge(_ args: SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult
    
    /**
     * Subscription
     */
    /// The balance with the price tier, the welcome offer and the experiment
    /// assignments; `storefrontCountry` is the App Store storefront when known.
    func fetchSubscriptionBalance(storefrontCountry: String?) async throws -> SdkSubscriptionBalanceResult
    /// Issues the welcome offer once for this network (idempotent server-side).
    func issueOnboardingOffer(surface: String, storefrontCountry: String?) async throws -> SdkOnboardingOffer
    /// The rating and reason an email feedback link carries.
    func onboardingFeedbackToken(_ token: String, rating: Int, reason: String) async throws -> SdkOnboardingFeedbackTokenResult
    /// Redeems a balance code, sent as typed, and answers what the redeem did
    /// (the sdk's RedeemBalanceCodeAndClassify: it reads the network's
    /// redeemed-code list itself when the redeem did not credit). A lost
    /// answer is its `unknown` outcome; this throws only without an api.
    func redeemBalanceCodeAndClassify(_ code: String) async throws -> SdkBalanceCodeRedeemClassification
    func getRedeemedBalanceCodes() async throws -> SdkGetNetworkRedeemedBalanceCodesResult
    
    /**
     * Network block locations: the sdk's blocked locations screen, opened on
     * the api. The caller owns it and closes it.
     */
    func openBlockedLocationsViewController() -> SdkBlockedLocationsViewController?
    
    /**
     * Network reliability
     */
    func getNetworkReliability() async throws -> SdkGetNetworkReliabilityResult
    
    /**
     * Settings
     */
    func loginWithSeedphrase(seedphrase: String) async throws -> AuthLoginResult
    func createInstantAccount(referralCode: String?, productUpdatesOptOut: Bool) async throws -> (jwt: String, seedphrase: String)
    func deleteAccount() async throws -> SdkNetworkDeleteResult
    /**
     * Delete account's warning about store subscriptions: the sdk's
     * AccountDeletionViewController, opened on the api. The caller owns it
     * and closes it. Nil without an api.
     */
    func openAccountDeletionViewController() -> SdkAccountDeletionViewController?

    /**
     * Account Management — Seedphrase
     */
    func generateSeedphrase() async throws -> SdkGenerateSeedphraseResult
    func regenerateSeedphrase() async throws -> SdkRegenerateSeedphraseResult

    /**
     * Account Management — Auth Methods
     */
    /// The network of the credential the api sends now, nil signed out.
    var signedInNetworkId: String? { get }
    /// The request alone. An attempt sends it with addAuth(_:askedBy:).
    func addAuth(_ args: SdkAddAuthArgs) async throws -> SdkAddAuthResult
    /// The account with its sign-in methods (GET /network/user).
    func networkUser() async throws -> SdkNetworkUser
    func removeAuth(authType: String) async throws -> SdkRemoveAuthResult
    /// The raw answer: a request error and the result's send error are both
    /// the caller's to judge (VerifySendNotice), so nothing is thrown.
    func authVerifySend(_ args: SdkAuthVerifySendArgs) async -> (result: SdkAuthVerifySendResult?, err: Error?)
    /// Throws on a request error or the result's error. The returned network
    /// jwt is the caller's to install or ignore.
    func authVerify(_ args: SdkAuthVerifyArgs) async throws -> SdkAuthVerifyResult

    /**
     * Account Management — Email change (sdk api_email_change.go,
     * api_recheck.go). What each request did, which the sdk looks up where the
     * answer was lost: a failure and the result's refusal are the caller's to
     * word (EmailChangeModel), so nothing is thrown. nil without an api.
     */
    func authEmailChange(newEmail: String) async -> SdkAuthEmailChangeRecheck?
    /// "" for a code already confirmed: only the other one is sent. `newEmail`
    /// is the address of the change that waits.
    func authEmailChangeConfirm(currentCode: String, newCode: String, newEmail: String) async -> SdkAuthEmailChangeConfirmRecheck?
    func authEmailChangeCancel() async -> (result: SdkAuthEmailChangeCancelResult?, err: Error?)

    /**
     * Account Management — Network Name
     */
    func changeNetworkName(_ newName: String) async throws -> SdkChangeNetworkNameResult
    func claimNetworkName(_ newName: String) async throws -> SdkClaimNetworkNameResult

    /**
     * Device
     */
    func getNetworkClients() async throws -> SdkNetworkClientsResult
    func deviceSetName(deviceId: SdkId, deviceName: String) async throws -> Void
}

extension UrApiServiceProtocol {
    func fetchSubscriptionBalance() async throws -> SdkSubscriptionBalanceResult {
        try await fetchSubscriptionBalance(storefrontCountry: nil)
    }
}
