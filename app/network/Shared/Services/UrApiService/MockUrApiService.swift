//
//  MockUrApiService.swift
//  networkTests
//
//  Created by Stuart Kuentzel on 7/5/25.
//

import Foundation
import URnetworkSdk

class MockUrApiService: UrApiServiceProtocol {
    func getLeaderboardRanking() async throws -> SdkGetNetworkRankingResult {
        return SdkGetNetworkRankingResult()
    }
    
    func setNetworkRankingPublic(_ isPublic: Bool) async throws {
        return
    }
    
    func sendFeedback(feedback: String, starCount: Int, emailReason: String) async throws -> SdkFeedbackSendResult {
        return SdkFeedbackSendResult()
    }
    
    func openLocationsViewController() -> SdkLocationsViewController? {
        return nil
    }
    
    func newReferralCodeEntry() -> SdkReferralCodeEntry? {
        return nil
    }
    
    func authLogin(_ args: SdkAuthLoginArgs) async throws -> AuthLoginResult {
        return AuthLoginResult.failure(LoginError.appleLoginFailed)
    }
    
    func createNetwork(_ args: SdkNetworkCreateArgs) async throws -> LoginNetworkResult {
        return LoginNetworkResult.failure(LoginError.appleLoginFailed)
    }

    func pendingSignUp(seedphrase: Bool) -> SdkPendingSignUp? {
        return nil
    }

    func authWalletChallenge(_ args: SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult {
        return SdkAuthWalletChallengeResult()
    }

    
    func issueOnboardingOffer(surface: String, storefrontCountry: String?) async throws -> SdkOnboardingOffer {
        let offer = SdkOnboardingOffer()
        offer.state = "active"
        offer.percentOff = 25
        offer.monthsFree = 3
        offer.firstYearUsd = 30
        offer.regularYearUsd = 40
        offer.expiresAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(5 * 24 * 3600))
        return offer
    }

    func onboardingFeedbackToken(_ token: String, rating: Int, reason: String) async throws -> SdkOnboardingFeedbackTokenResult {
        let result = SdkOnboardingFeedbackTokenResult()
        result.ok = true
        result.rating = rating
        result.reason = reason
        return result
    }

    func fetchSubscriptionBalance(storefrontCountry: String?) async throws -> SdkSubscriptionBalanceResult {
        return SdkSubscriptionBalanceResult()
    }
    
    func openBlockedLocationsViewController() -> SdkBlockedLocationsViewController? {
        return nil
    }
    
    func openAccountDeletionViewController() -> SdkAccountDeletionViewController? {
        return nil
    }
    
    func createAuthCode() async throws -> SdkAuthCodeCreateResult {
        return SdkAuthCodeCreateResult()
    }
    
    func getNetworkReliability() async throws -> SdkGetNetworkReliabilityResult {
        return SdkGetNetworkReliabilityResult()
    }
    
    func deleteAccount() async throws -> SdkNetworkDeleteResult {
        return SdkNetworkDeleteResult()
    }
    
    func loginWithSeedphrase(seedphrase: String) async throws -> AuthLoginResult {
        return AuthLoginResult.failure(LoginError.inProgress)
    }
    
    func createInstantAccount(referralCode: String?, productUpdatesOptOut: Bool) async throws -> (jwt: String, seedphrase: String) {
        return ("mock-jwt", "mock seedphrase words here for testing purposes only")
    }
    
    func generateSeedphrase() async throws -> SdkGenerateSeedphraseResult {
        return SdkGenerateSeedphraseResult()
    }
    
    func regenerateSeedphrase() async throws -> SdkRegenerateSeedphraseResult {
        return SdkRegenerateSeedphraseResult()
    }
    
    var signedInNetworkId: String? = "00000000-0000-0000-0000-000000000001"

    func networkUser() async throws -> SdkNetworkUser {
        return SdkNetworkUser()
    }

    func addAuth(_ args: SdkAddAuthArgs) async throws -> SdkAddAuthResult {
        return SdkAddAuthResult()
    }
    
    func authVerifySend(_ args: SdkAuthVerifySendArgs) async -> (result: SdkAuthVerifySendResult?, err: Error?) {
        return (SdkAuthVerifySendResult(), nil)
    }
    
    func authVerify(_ args: SdkAuthVerifyArgs) async throws -> SdkAuthVerifyResult {
        return SdkAuthVerifyResult()
    }

    func authEmailChange(newEmail: String) async -> SdkAuthEmailChangeRecheck? {
        let change = SdkAuthEmailChangeRecheck()
        change.outcome = SdkRecheckOutcomeDone
        change.result = SdkAuthEmailChangeResult()
        return change
    }

    func authEmailChangeConfirm(currentCode: String, newCode: String, newEmail: String) async -> SdkAuthEmailChangeConfirmRecheck? {
        let change = SdkAuthEmailChangeConfirmRecheck()
        change.outcome = SdkRecheckOutcomeDone
        change.result = SdkAuthEmailChangeConfirmResult()
        return change
    }

    func authEmailChangeCancel() async -> (result: SdkAuthEmailChangeCancelResult?, err: Error?) {
        return (SdkAuthEmailChangeCancelResult(), nil)
    }

    func removeAuth(authType: String) async throws -> SdkRemoveAuthResult {
        return SdkRemoveAuthResult()
    }
    
    func changeNetworkName(_ newName: String) async throws -> SdkChangeNetworkNameResult {
        return SdkChangeNetworkNameResult()
    }
    
    func claimNetworkName(_ newName: String) async throws -> SdkClaimNetworkNameResult {
        return SdkClaimNetworkNameResult()
    }
    
    func redeemBalanceCodeAndClassify(_ code: String) async throws -> SdkBalanceCodeRedeemClassification {
        return SdkBalanceCodeRedeemClassification()
    }
    
    func getRedeemedBalanceCodes() async throws -> SdkGetNetworkRedeemedBalanceCodesResult {
        return SdkGetNetworkRedeemedBalanceCodesResult()
    }
    
    func authCodeLogin(_ args: SdkAuthCodeLoginArgs) async throws -> SdkAuthCodeLoginResult {
        return SdkAuthCodeLoginResult()
    }

    func getNetworkClients() async throws -> SdkNetworkClientsResult {
        return SdkNetworkClientsResult()
    }

    func deviceSetName(deviceId: SdkId, deviceName: String) async throws -> Void {
        return
    }

}
