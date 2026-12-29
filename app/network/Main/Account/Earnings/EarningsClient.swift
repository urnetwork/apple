//
//  EarningsClient.swift
//  URnetwork
//
//  The Earnings screen's door to the SDK: the account's epoch history, the
//  Bittensor wallet attached to this device's provider client, the gas key,
//  the settlement-vault claims, the settlement v2 accounts and their claim,
//  the capture the flag slots won and not claimed (GET /sn/ctf/client), and
//  the network's Top 200 standing on the Protocol leaderboard (GET
//  /sn/top/me). Claims are direct between the SDK on this
//  device and the vault contracts; nothing here goes through a URnetwork API
//  at claim time.
//

import Foundation
import URnetworkSdk

final class EarningsSubscription {
    private let onCancel: () -> Void

    init(_ onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }

    deinit {
        onCancel()
    }
}

protocol EarningsClient: AnyObject {

    // utilities
    func validateSs58(_ address: String) -> Bool
    func shortSs58(_ address: String) -> String
    func formatAlpha(rao: Int64) -> String
    /// an epoch's share for the history: "0.71%", "<0.01%" for a share under
    /// one basis point that paid, "0%" for none (SdkFormatEpochShare)
    func formatEpochShare(_ shareBps: Int64, amountRao: Int64) -> String

    // wallet
    /// the challenge the coldkey signs to prove itself (purpose "connect";
    /// the args come from the SDK wallet-connect session)
    func walletChallenge(_ args: SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult
    /// unauthenticated check; runs before the address is sent anywhere else
    func validateWallet(_ address: String) async throws -> SnWalletValidation
    func cachedWallet() -> SnWalletInfo?
    func fetchWallet() async throws -> SnWalletInfo?
    /// fetchWallet's read with what it says of the network's payout wallets:
    /// whether the owner can disconnect one, and whether there is any
    func fetchWalletRead() async throws -> SnWalletRead
    func connectWallet(coldkeySs58: String, signature: String, message: String) async throws -> SnWalletInfo
    func observeWallet(_ onChange: @escaping (SnWalletInfo?) -> Void) -> EarningsSubscription

    // payout wallet disconnect: the raw answers, which the sheet words
    // (WalletDisconnectModel)
    /// emails the code that confirms the disconnect (POST
    /// /sn/wallet/disconnect-code)
    func walletDisconnectCode() async -> (result: SdkSnWalletDisconnectCodeResult?, err: Error?)
    /// disconnects the network's payout wallet with the emailed code (POST
    /// /sn/wallet/disconnect)
    func walletDisconnect(code: String) async -> (result: SdkSnWalletDisconnectResult?, err: Error?)

    // gas key and claims
    /// stores the vault and coordinator addresses from the server's epoch
    /// endpoint; claims report "chain_not_configured" until this has run once
    func syncChainSettings() async throws
    func gasKey() -> SnGasKeyInfo?
    func gasBalanceTao() async throws -> Double
    /// the vault claims, with the current epoch's schedule when the SDK could
    /// read the coordinator's policy
    func claims() async throws -> (claims: [SnEpochClaimInfo], totalClaimableRao: Int64, schedule: SnEpochScheduleInfo?)
    func claim(epochs: [Int64], onEvent: @escaping (SnClaimEvent) -> Void)

    // settlement v2
    /// vault2 and the explorer link from the chain settings; v2 claims are
    /// not configured while vault2 is unset (before activation)
    func ledgerChain() -> SnLedgerChainInfo
    /// the coldkey's v2 accounts, one per pool, and the pools the operator
    /// could not read just now; throws when the ledger cannot be read
    /// (ledger_unavailable), which is never zero
    func ledgerAccounts() async throws -> SnLedgerAccountsInfo
    func ledgerClaim(onEvent: @escaping (SnLedgerClaimEvent) -> Void)
    /// what URnetwork's claim relay says of the network's balance; nil when
    /// the sdk can't ask
    func claimStatus() async -> SnClaimStatusInfo?
    /// asks URnetwork to claim a coldkey's balance now
    func claimNow(coldkeySs58: String) async -> SnClaimNowOutcome
    /// every capture the flag slot the network's clients won whose award is
    /// not claimed yet, newest first (GET /sn/ctf/client), none without one,
    /// and whether the answer is the network's or this client's alone; nil
    /// when the read failed or its answer could not be read, which keeps the
    /// last good read's lines (every app, 2026-11-12)
    func ctfUnclaimedWins() async -> SnCtfWinsAnswer?

    // points history and the Top 200 standing
    func accountEpochs() async throws -> [AccountEpochInfo]
    /// GET /sn/top/me: the network on the Protocol leaderboard, from the
    /// same snapshot as the board (apple/LEADERTOP.md §8)
    func topMe() async throws -> SnTopMeResultInfo
}

/// The SDK-backed client. The device methods run in this process (they need
/// local state, the api and the chain, not the tunnel), so they work whether
/// or not the extension is up.
final class EarningsSdkClient: EarningsClient {

    private let api: SdkApi?
    private let urApiService: UrApiServiceProtocol
    private let device: SdkDeviceRemote?

    init(api: SdkApi?, urApiService: UrApiServiceProtocol, device: SdkDeviceRemote?) {
        self.api = api
        self.urApiService = urApiService
        self.device = device
    }

    private func requireApi() throws -> SdkApi {
        guard let api else {
            throw EarningsClientError.sdkUnavailable
        }
        return api
    }

    private func requireDevice() throws -> SdkDeviceRemote {
        guard let device else {
            throw EarningsClientError.sdkUnavailable
        }
        return device
    }

    /// An SDK result's error as a client error (nil for none). The POST
    /// /sn/wallet signature mismatch keeps its own case for the connect flow;
    /// any other error reads "code: message", or the code alone.
    static func error(_ snError: SdkSnError?) -> EarningsClientError? {
        guard let snError else {
            return nil
        }
        if snError.code == EarningsClientError.signatureMismatchCode {
            return .signatureMismatch(snError.message)
        }
        if snError.message.isEmpty {
            return .message(snError.code)
        }
        return .message("\(snError.code): \(snError.message)")
    }

    private static func wallet(from sdkWallet: SdkSnWallet) -> SnWalletInfo {
        SnWalletInfo(
            coldkeySs58: sdkWallet.coldkeySs58,
            clientId: sdkWallet.clientId,
            setAtMillis: sdkWallet.setAtMillis
        )
    }

    // MARK: utilities

    func validateSs58(_ address: String) -> Bool {
        SdkValidateSs58(address)
    }

    func shortSs58(_ address: String) -> String {
        SdkShortSs58(address)
    }

    func formatAlpha(rao: Int64) -> String {
        SdkFormatAlpha(rao)
    }

    func formatEpochShare(_ shareBps: Int64, amountRao: Int64) -> String {
        SdkFormatEpochShare(shareBps, amountRao)
    }

    // MARK: wallet

    func walletChallenge(_ args: SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult {
        try await urApiService.authWalletChallenge(args)
    }

    func validateWallet(_ address: String) async throws -> SnWalletValidation {
        let api = try requireApi()
        let result: SdkSnValidateWalletResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnValidateWalletCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            api.snValidateWallet(address, callback: callback)
        }
        return SnWalletValidation(
            validSyntax: result.validSyntax,
            existsOnChain: result.existsOnChain,
            banned: result.banned,
            message: result.message
        )
    }

    func cachedWallet() -> SnWalletInfo? {
        guard let sdkWallet = device?.getSnWallet(), !sdkWallet.coldkeySs58.isEmpty else {
            return nil
        }
        return Self.wallet(from: sdkWallet)
    }

    func fetchWallet() async throws -> SnWalletInfo? {
        try await fetchWalletRead().wallet
    }

    func fetchWalletRead() async throws -> SnWalletRead {
        let device = try requireDevice()
        let result: SdkSnGetWalletResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnGetWalletCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            // refreshes the device's wallet cache from the server as well
            device.syncSnWallet(callback)
        }
        var wallet: SnWalletInfo?
        if let sdkWallet = result.wallet, !sdkWallet.coldkeySs58.isEmpty {
            wallet = Self.wallet(from: sdkWallet)
        }
        // the sdk decides from every wallet on the account, as the server does
        return SnWalletRead(
            wallet: wallet,
            disconnectable: result.disconnectable(),
            hasWallet: result.hasWallet()
        )
    }

    func walletDisconnectCode() async -> (result: SdkSnWalletDisconnectCodeResult?, err: Error?) {
        guard let api else {
            return (nil, EarningsClientError.sdkUnavailable)
        }
        return await withCheckedContinuation { continuation in
            let callback = SnWalletDisconnectCodeCallback { result, err in
                continuation.resume(returning: (result, err))
            }
            api.snWalletDisconnectCode(callback)
        }
    }

    func walletDisconnect(code: String) async -> (result: SdkSnWalletDisconnectResult?, err: Error?) {
        guard let api else {
            return (nil, EarningsClientError.sdkUnavailable)
        }
        return await withCheckedContinuation { continuation in
            let callback = SnWalletDisconnectCallback { result, err in
                continuation.resume(returning: (result, err))
            }
            // the sdk normalizes the code (NormalizeEmailChangeCode)
            api.snWalletDisconnect(code, callback: callback)
        }
    }

    func connectWallet(coldkeySs58: String, signature: String, message: String) async throws -> SnWalletInfo {
        let device = try requireDevice()
        let result: SdkSnConnectWalletResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnConnectWalletCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            device.connectSnWallet(coldkeySs58, signature: signature, message: message, callback: callback)
        }
        guard let sdkWallet = result.wallet, !sdkWallet.coldkeySs58.isEmpty else {
            throw EarningsClientError.emptyResult
        }
        return Self.wallet(from: sdkWallet)
    }

    func observeWallet(_ onChange: @escaping (SnWalletInfo?) -> Void) -> EarningsSubscription {
        guard let device else {
            return EarningsSubscription {}
        }
        let listener = SnWalletChangeListener { sdkWallet in
            if let sdkWallet, !sdkWallet.coldkeySs58.isEmpty {
                onChange(Self.wallet(from: sdkWallet))
            } else {
                onChange(nil)
            }
        }
        let sub = device.add(listener)
        return EarningsSubscription {
            sub?.close()
            // keeps the listener alive for the life of the subscription
            _ = listener
        }
    }

    // MARK: gas key and claims

    func syncChainSettings() async throws {
        let device = try requireDevice()
        let _: SdkSnEpochResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnEpochCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                continuation.resume(returning: result)
            }
            device.syncSnChainSettings(callback)
        }
    }

    func gasKey() -> SnGasKeyInfo? {
        guard let key = device?.getSnGasKey(), !key.address.isEmpty else {
            return nil
        }
        return SnGasKeyInfo(address: key.address, mirrorSs58: key.mirrorSs58)
    }

    func gasBalanceTao() async throws -> Double {
        let device = try requireDevice()
        let result: SdkSnGasBalanceResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnGasBalanceCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            device.snGasBalance(callback)
        }
        return result.tao
    }

    func claims() async throws -> (claims: [SnEpochClaimInfo], totalClaimableRao: Int64, schedule: SnEpochScheduleInfo?) {
        let device = try requireDevice()
        let result: SdkSnClaimsResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnClaimsCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            device.snClaims(callback)
        }
        var claims: [SnEpochClaimInfo] = []
        if let list = result.claims {
            for i in 0..<list.len() {
                guard let claim = list.get(i) else { continue }
                claims.append(SnEpochClaimInfo(
                    epoch: claim.epoch,
                    shareBps: claim.shareBps,
                    amountRao: claim.amountRao,
                    status: SnClaimStatus(sdkStatus: claim.status),
                    claimOpenBlock: claim.claimOpenBlock,
                    expiryBlock: claim.expiryBlock,
                    txHash: claim.txHash
                ))
            }
        }
        var schedule: SnEpochScheduleInfo?
        if let sdkSchedule = result.schedule {
            schedule = SnEpochScheduleInfo(
                epoch: sdkSchedule.epoch,
                endMillis: sdkSchedule.endMillis,
                claimOpenMillis: sdkSchedule.claimOpenMillis,
                expiryMillis: sdkSchedule.expiryMillis,
                epochBlocks: sdkSchedule.epochBlocks
            )
        }
        return (claims, result.totalClaimableRao, schedule)
    }

    func claim(epochs: [Int64], onEvent: @escaping (SnClaimEvent) -> Void) {
        guard let device, let list = SdkInt64List() else {
            for epoch in epochs {
                onEvent(.failed(epoch: epoch, message: "local_state_unavailable"))
            }
            onEvent(.done)
            return
        }
        for epoch in epochs {
            list.add(epoch)
        }
        device.snClaim(list, callback: SnClaimCallbackBridge(onEvent))
    }

    // MARK: settlement v2

    func ledgerChain() -> SnLedgerChainInfo {
        guard let settings = device?.getSnChainSettings() else {
            return .unconfigured
        }
        return SnLedgerChainInfo(vault2Address: settings.vault2Address, explorerTxUrl: settings.explorerTxUrl)
    }

    func ledgerAccounts() async throws -> SnLedgerAccountsInfo {
        let device = try requireDevice()
        let result: SdkSnLedgerAccountsResult = try await withCheckedThrowingContinuation { continuation in
            let callback = SnLedgerAccountsCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                continuation.resume(returning: result)
            }
            device.snLedgerAccounts(callback)
        }
        return try Self.ledgerAccounts(from: result)
    }

    /// The accounts of an SDK ledger read, and the pools it could not read
    /// (a partial answer). Its error (ledger_unavailable above all) throws,
    /// and so does a read with no list: the balances are unavailable then,
    /// never zero.
    static func ledgerAccounts(from result: SdkSnLedgerAccountsResult) throws -> SnLedgerAccountsInfo {
        if let error = Self.error(result.error) {
            throw error
        }
        guard let list = result.accounts else {
            throw EarningsClientError.emptyResult
        }
        var accounts: [SnLedgerAccountInfo] = []
        for i in 0..<list.len() {
            guard let account = list.get(i) else { continue }
            accounts.append(SnLedgerAccountInfo(
                vault: account.vault,
                noId: account.noId,
                index: account.index,
                finalizedRao: account.finalizedRao,
                claimableRao: account.claimableRao,
                paidRao: account.paidRao,
                pending: account.pending,
                pendingRao: account.pendingRao,
                kind: SnLedgerPoolKind(sdkKind: account.kind)
            ))
        }
        return SnLedgerAccountsInfo(accounts: accounts, unavailablePools: unavailablePools(from: result.unavailablePools))
    }

    /// The pools an SDK answer could not read; none for a whole answer.
    static func unavailablePools(from list: SdkSnLedgerUnavailablePoolList?) -> [SnLedgerUnavailablePool] {
        guard let list else {
            return []
        }
        var pools: [SnLedgerUnavailablePool] = []
        for i in 0..<list.len() {
            guard let pool = list.get(i) else { continue }
            pools.append(SnLedgerUnavailablePool(vault: pool.vault, noId: pool.noId, kind: SnLedgerPoolKind(sdkKind: pool.kind)))
        }
        return pools
    }

    func ledgerClaim(onEvent: @escaping (SnLedgerClaimEvent) -> Void) {
        guard let device else {
            // no account is known here; the failure names none
            onEvent(.failed(noId: 0, index: 0, message: "local_state_unavailable"))
            onEvent(.done)
            return
        }
        device.snLedgerClaim(SnLedgerClaimCallbackBridge(onEvent))
    }

    func claimStatus() async -> SnClaimStatusInfo? {
        guard let device else {
            return nil
        }
        let result: SdkSnClaimStatusResult? = await withCheckedContinuation { continuation in
            device.snClaimStatus(SnClaimStatusCallback { result, _ in
                continuation.resume(returning: result)
            })
        }
        guard let result else {
            return nil
        }
        return Self.claimStatus(from: result)
    }

    /// The relay's answer as the screens read it. An error leaves the balances
    /// unavailable, never zero.
    static func claimStatus(from result: SdkSnClaimStatusResult) -> SnClaimStatusInfo {
        var accounts: [SnClaimRelayAccountInfo] = []
        if let list = result.accounts {
            for i in 0..<list.len() {
                guard let account = list.get(i) else { continue }
                accounts.append(SnClaimRelayAccountInfo(
                    coldkeySs58: account.coldkeySs58,
                    noId: account.noId,
                    kind: SnLedgerPoolKind(sdkKind: account.kind),
                    claimableRao: account.claimableRao,
                    claimTxHash: account.claimTxHash,
                    claimTxUrl: account.claimTxUrl,
                    claimAmountRao: account.claimAmountRao
                ))
            }
        }
        return SnClaimStatusInfo(
            relayState: result.relayState,
            coldkeySs58: result.coldkeySs58,
            action: result.action,
            reason: result.reason,
            claimableRao: result.claimableRao,
            valueTaoRao: result.valueTaoRao,
            pendingRao: result.pendingRao,
            claimNowAvailable: result.claimNowAvailable,
            claimNowReason: result.claimNowReason,
            claimNowNextAtMillis: result.claimNowNextAtMillis,
            selfClaimAvailable: result.selfClaimAvailable,
            selfClaimNeedsGas: result.selfClaimNeedsGas,
            automaticThresholdRao: result.automaticThresholdRao,
            automaticThresholdTaoRao: result.automaticThresholdTaoRao,
            transferFloorTaoRao: result.transferFloorTaoRao,
            transferFloorRao: result.transferFloorRao,
            claimNowPeriodDays: result.claimNowPeriodDays,
            unavailable: result.error != nil,
            showsTile: result.showsTile,
            showsClaimed: result.showsClaimed,
            claimTxUrl: result.claimTxUrl,
            claimAmountRao: result.claimAmountRao,
            accounts: accounts,
            unavailablePools: unavailablePools(from: result.unavailablePools)
        )
    }

    func claimNow(coldkeySs58: String) async -> SnClaimNowOutcome {
        guard let device else {
            return .failed(SnClaimText.claimNowFailed(code: ""))
        }
        let result: SdkSnClaimNowResult? = await withCheckedContinuation { continuation in
            device.snClaimNow(coldkeySs58, callback: SnClaimNowCallback { result, _ in
                continuation.resume(returning: result)
            })
        }
        guard let result else {
            return .failed(SnClaimText.claimNowFailed(code: ""))
        }
        if let error = result.error {
            return .failed(SnClaimText.claimNowFailed(code: error.code))
        }
        if result.requested {
            return .requested
        }
        return .refused(reason: result.reason, nextAtMillis: result.nextAtMillis)
    }

    func ctfUnclaimedWins() async -> SnCtfWinsAnswer? {
        guard let device else {
            return nil
        }
        let result: SdkSnCtfClientResult? = await withCheckedContinuation { continuation in
            device.snCtfClient(SnCtfClientCallback { result, _ in
                continuation.resume(returning: result)
            })
        }
        guard let result else {
            return nil
        }
        return Self.ctfUnclaimedWins(from: result)
    }

    /// Every slot won whose award is not claimed yet (sdk UnclaimedWins),
    /// newest first, none for none, and the client the answer is for (sdk
    /// ClientId, "" for the network's). An answer that could not be read (an
    /// Error, or no list, which the sdk always sends) is nil: a read that
    /// failed, which keeps the lines and never says there was no win. The
    /// sdk never lets this route sign the user out, whatever it answers
    /// (sdk-ctf-v2 §1).
    static func ctfUnclaimedWins(from result: SdkSnCtfClientResult) -> SnCtfWinsAnswer? {
        guard result.error == nil, let list = result.unclaimedWins else {
            return nil
        }
        var wins: [SnCtfWinInfo] = []
        for i in 0..<list.len() {
            guard let win = list.get(i), let info = SnCtfWinInfo(role: win.role, country: win.country, epoch: win.epoch) else {
                continue
            }
            wins.append(info)
        }
        return SnCtfWinsAnswer(
            wins: SnCtfWinInfo.newestFirst(wins),
            clientId: result.clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // MARK: points history and the Top 200 standing

    func accountEpochs() async throws -> [AccountEpochInfo] {
        let api = try requireApi()
        let result: SdkAccountEpochsResult = try await withCheckedThrowingContinuation { continuation in
            let callback = AccountEpochsCallback { result, err in
                if let err {
                    continuation.resume(throwing: err)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: EarningsClientError.emptyResult)
                    return
                }
                if let error = Self.error(result.error) {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: result)
            }
            api.accountEpochs(callback)
        }
        var epochs: [AccountEpochInfo] = []
        if let list = result.epochs {
            for i in 0..<list.len() {
                guard let epoch = list.get(i) else { continue }
                epochs.append(AccountEpochInfo(
                    epoch: epoch.epoch,
                    startMillis: epoch.startMillis,
                    endMillis: epoch.endMillis,
                    points: epoch.points,
                    shareBps: epoch.shareBps,
                    amountRao: epoch.amountRao
                ))
            }
        }
        return epochs
    }

    func topMe() async throws -> SnTopMeResultInfo {
        let api = try requireApi()
        return try await withCheckedThrowingContinuation { continuation in
            api.fetchTopMe { result in
                continuation.resume(with: result)
            }
        }
    }
}

// MARK: SDK callback bridges

private class SnValidateWalletCallback: SdkCallback<SdkSnValidateWalletResult, SdkSnValidateWalletCallbackProtocol>, SdkSnValidateWalletCallbackProtocol {
    func result(_ result: SdkSnValidateWalletResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnGetWalletCallback: SdkCallback<SdkSnGetWalletResult, SdkSnGetWalletCallbackProtocol>, SdkSnGetWalletCallbackProtocol {
    func result(_ result: SdkSnGetWalletResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnWalletDisconnectCodeCallback: OneShotSdkCallback<SdkSnWalletDisconnectCodeResult, SdkSnWalletDisconnectCodeCallbackProtocol>, SdkSnWalletDisconnectCodeCallbackProtocol {
    func result(_ result: SdkSnWalletDisconnectCodeResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnWalletDisconnectCallback: OneShotSdkCallback<SdkSnWalletDisconnectResult, SdkSnWalletDisconnectCallbackProtocol>, SdkSnWalletDisconnectCallbackProtocol {
    func result(_ result: SdkSnWalletDisconnectResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnConnectWalletCallback: SdkCallback<SdkSnConnectWalletResult, SdkSnConnectWalletCallbackProtocol>, SdkSnConnectWalletCallbackProtocol {
    func result(_ result: SdkSnConnectWalletResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnEpochCallback: SdkCallback<SdkSnEpochResult, SdkSnEpochCallbackProtocol>, SdkSnEpochCallbackProtocol {
    func result(_ result: SdkSnEpochResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnGasBalanceCallback: SdkCallback<SdkSnGasBalanceResult, SdkSnGasBalanceCallbackProtocol>, SdkSnGasBalanceCallbackProtocol {
    func result(_ result: SdkSnGasBalanceResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnClaimsCallback: SdkCallback<SdkSnClaimsResult, SdkSnClaimsCallbackProtocol>, SdkSnClaimsCallbackProtocol {
    func result(_ result: SdkSnClaimsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class AccountEpochsCallback: SdkCallback<SdkAccountEpochsResult, SdkAccountEpochsCallbackProtocol>, SdkAccountEpochsCallbackProtocol {
    func result(_ result: SdkAccountEpochsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnLedgerAccountsCallback: SdkCallback<SdkSnLedgerAccountsResult, SdkSnLedgerAccountsCallbackProtocol>, SdkSnLedgerAccountsCallbackProtocol {
    func result(_ result: SdkSnLedgerAccountsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnClaimStatusCallback: SdkCallback<SdkSnClaimStatusResult, SdkSnClaimStatusCallbackProtocol>, SdkSnClaimStatusCallbackProtocol {
    func result(_ result: SdkSnClaimStatusResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnClaimNowCallback: SdkCallback<SdkSnClaimNowResult, SdkSnClaimNowCallbackProtocol>, SdkSnClaimNowCallbackProtocol {
    func result(_ result: SdkSnClaimNowResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class SnCtfClientCallback: SdkCallback<SdkSnCtfClientResult, SdkSnCtfClientCallbackProtocol>, SdkSnCtfClientCallbackProtocol {
    func result(_ result: SdkSnCtfClientResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

/// The SDK reports each epoch's claim as it is sent and confirmed.
private final class SnClaimCallbackBridge: NSObject, SdkSnClaimCallbackProtocol {

    private let onEvent: (SnClaimEvent) -> Void

    init(_ onEvent: @escaping (SnClaimEvent) -> Void) {
        self.onEvent = onEvent
    }

    func sent(_ epoch: Int64, txHash: String?) {
        onEvent(.sent(epoch: epoch, txHash: txHash ?? ""))
    }

    func confirmed(_ epoch: Int64, txHash: String?, amountRao: Int64) {
        onEvent(.confirmed(epoch: epoch, txHash: txHash ?? "", amountRao: amountRao))
    }

    func failed(_ epoch: Int64, message: String?) {
        onEvent(.failed(epoch: epoch, message: message ?? "claim_failed"))
    }

    func done() {
        onEvent(.done)
    }
}

/// The SDK reports each v2 account's claim as it is sent and confirmed.
final class SnLedgerClaimCallbackBridge: NSObject, SdkSnLedgerClaimCallbackProtocol {

    private let onEvent: (SnLedgerClaimEvent) -> Void

    init(_ onEvent: @escaping (SnLedgerClaimEvent) -> Void) {
        self.onEvent = onEvent
    }

    func sent(_ noId: Int64, index: Int64, txHash: String?) {
        onEvent(.sent(noId: noId, index: index, txHash: txHash ?? ""))
    }

    func confirmed(_ noId: Int64, index: Int64, txHash: String?, amountRao: Int64) {
        onEvent(.confirmed(noId: noId, index: index, txHash: txHash ?? "", amountRao: amountRao))
    }

    func failed(_ noId: Int64, index: Int64, message: String?) {
        onEvent(.failed(noId: noId, index: index, message: message ?? "claim_failed"))
    }

    func done() {
        onEvent(.done)
    }
}

private final class SnWalletChangeListener: NSObject, SdkSnWalletChangeListenerProtocol {

    private let onChange: (SdkSnWallet?) -> Void

    init(_ onChange: @escaping (SdkSnWallet?) -> Void) {
        self.onChange = onChange
    }

    func snWalletChanged(_ wallet: SdkSnWallet?) {
        onChange(wallet)
    }
}

/// Canned data for previews.
final class EarningsPreviewClient: EarningsClient {

    var wallet: SnWalletInfo?
    var topInfo: SnTopMeResultInfo?
    var epochRows: [AccountEpochInfo]
    var claimRows: [SnEpochClaimInfo]
    var scheduleInfo: SnEpochScheduleInfo?
    var gasTao: Double
    var ledgerRows: [SnLedgerAccountInfo]
    var ledgerChainInfo: SnLedgerChainInfo

    init(
        wallet: SnWalletInfo? = nil,
        top: SnTopMeResultInfo? = nil,
        epochs: [AccountEpochInfo] = [],
        claims: [SnEpochClaimInfo] = [],
        schedule: SnEpochScheduleInfo? = nil,
        gasTao: Double = 0,
        ledger: [SnLedgerAccountInfo] = [],
        ledgerChain: SnLedgerChainInfo = .unconfigured
    ) {
        self.wallet = wallet
        self.topInfo = top
        self.epochRows = epochs
        self.claimRows = claims
        self.scheduleInfo = schedule
        self.gasTao = gasTao
        self.ledgerRows = ledger
        self.ledgerChainInfo = ledgerChain
    }

    func validateSs58(_ address: String) -> Bool { SnAlpha.looksLikeSs58(address) }
    func shortSs58(_ address: String) -> String { SnAlpha.shortSs58(address) }
    func formatAlpha(rao: Int64) -> String { SnAlpha.format(rao: rao) }
    func formatEpochShare(_ shareBps: Int64, amountRao: Int64) -> String { SnAlpha.formatEpochShare(shareBps, amountRao: amountRao) }
    func walletChallenge(_ args: SdkAuthWalletChallengeArgs) async throws -> SdkAuthWalletChallengeResult {
        let result = SdkAuthWalletChallengeResult()
        result.messageTemplate = "Sign in to URnetwork\nChallenge: preview\nTimestamp: 1757340000"
        result.expiresIn = 300
        return result
    }
    func validateWallet(_ address: String) async throws -> SnWalletValidation {
        SnWalletValidation(validSyntax: true, existsOnChain: true, banned: false, message: "")
    }
    func cachedWallet() -> SnWalletInfo? { wallet }
    func fetchWallet() async throws -> SnWalletInfo? { wallet }
    func connectWallet(coldkeySs58: String, signature: String, message: String) async throws -> SnWalletInfo {
        let connected = SnWalletInfo(coldkeySs58: coldkeySs58, clientId: "", setAtMillis: Int64(Date().timeIntervalSince1970 * 1000))
        wallet = connected
        return connected
    }
    func observeWallet(_ onChange: @escaping (SnWalletInfo?) -> Void) -> EarningsSubscription { EarningsSubscription {} }
    func syncChainSettings() async throws {}
    func gasKey() -> SnGasKeyInfo? {
        SnGasKeyInfo(address: "0x1111111111111111111111111111111111111111", mirrorSs58: "5GrwvaEF5zXb26Fz9rcQpDWS57CtERHpNehXCPcNoHGKutQY")
    }
    func gasBalanceTao() async throws -> Double { gasTao }
    func claims() async throws -> (claims: [SnEpochClaimInfo], totalClaimableRao: Int64, schedule: SnEpochScheduleInfo?) {
        (claimRows, claimRows.filter { $0.status == .claimable }.reduce(0) { $0 + $1.amountRao }, scheduleInfo)
    }
    func claim(epochs: [Int64], onEvent: @escaping (SnClaimEvent) -> Void) {
        for epoch in epochs {
            onEvent(.sent(epoch: epoch, txHash: "0xabc"))
            onEvent(.confirmed(epoch: epoch, txHash: "0xabc", amountRao: claimRows.first { $0.epoch == epoch }?.amountRao ?? 0))
        }
        onEvent(.done)
    }
    func ledgerChain() -> SnLedgerChainInfo { ledgerChainInfo }
    func ledgerAccounts() async throws -> SnLedgerAccountsInfo { SnLedgerAccountsInfo(accounts: ledgerRows) }
    func ledgerClaim(onEvent: @escaping (SnLedgerClaimEvent) -> Void) {
        for account in ledgerRows where account.claimableRao > 0 {
            onEvent(.sent(noId: account.noId, index: account.index, txHash: "0xabc"))
            onEvent(.confirmed(noId: account.noId, index: account.index, txHash: "0xabc", amountRao: account.claimableRao))
        }
        onEvent(.done)
    }
    func accountEpochs() async throws -> [AccountEpochInfo] { epochRows }
    func topMe() async throws -> SnTopMeResultInfo {
        guard let topInfo else {
            throw EarningsClientError.emptyResult
        }
        return topInfo
    }
}

/// Without a relay, as in previews and the test doubles: nothing to say, and
/// Claim now can't be asked; and no capture the flag win to name (the
/// network's answer, with none).
extension EarningsClient {
    func claimStatus() async -> SnClaimStatusInfo? { nil }
    func claimNow(coldkeySs58: String) async -> SnClaimNowOutcome { .failed("unavailable") }
    func ctfUnclaimedWins() async -> SnCtfWinsAnswer? { SnCtfWinsAnswer(wins: []) }
}

/// Without the sdk's wallet read, as in previews and the test doubles: the
/// wallet alone, with nothing to disconnect, and no disconnect to ask for.
extension EarningsClient {
    func fetchWalletRead() async throws -> SnWalletRead {
        let wallet = try await fetchWallet()
        return SnWalletRead(wallet: wallet, disconnectable: false, hasWallet: wallet != nil)
    }
    func walletDisconnectCode() async -> (result: SdkSnWalletDisconnectCodeResult?, err: Error?) {
        (nil, EarningsClientError.sdkUnavailable)
    }
    func walletDisconnect(code: String) async -> (result: SdkSnWalletDisconnectResult?, err: Error?) {
        (nil, EarningsClientError.sdkUnavailable)
    }
}
