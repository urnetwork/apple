//
//  PurchaseReporter.swift
//  URnetwork
//

// The App Store's transaction stream: not part of the direct-download build,
// which bills through Stripe and does not link StoreKit (see BillingDistribution).
#if !DIRECT_DOWNLOAD
import Foundation
import StoreKit
import URnetworkSdk

/**
 * The outcome of one report-then-finish pass over a verified transaction.
 * Only the first three are terminal server answers; the rest leave the
 * transaction UNFINISHED (StoreKit keeps redelivering it — the built-in
 * crash/retry recovery) with the JWS persisted on top as belt-and-braces.
 */
enum PurchaseReportOutcome {
    /**
     * `credited` or `already_credited`: the server has (or already had) the
     * credit for THIS session's network. The transaction was finished and the
     * persisted proof dropped. This is the signal to start the confirmation
     * poll.
     */
    case credited
    /**
     * Terminal: the proof verified but the purchase is linked to a DIFFERENT
     * network. The transaction was finished (it is real, and the linked
     * network gets its credit via webhook/reconciler) — surface "purchased
     * under a different account".
     */
    case wrongNetwork
    /**
     * Terminal: the server says the proof will never verify. The transaction
     * was finished so StoreKit stops redelivering it.
     */
    case invalid
    /**
     * Terminal: a sandbox purchase (a TestFlight build) that the server
     * refused because this account is not one of its internal testers
     * (`SdkIsSandboxPurchaseRefusal`; owner 2026-11-17, "Keep buttons, neutral
     * notice"). Test purchases are free, so they unlock nothing. Finished like
     * `invalid`; the UI shows the neutral line "Test purchases in test builds
     * don't unlock Pro." and never a way to pay elsewhere.
     */
    case sandboxPurchase
    /**
     * No session api exists yet (logged out, or the network space is still
     * initializing). The JWS is persisted, the transaction is NOT finished,
     * and reporting is deferred until a session exists
     * (`AppStoreTransactionMonitor.retryDeferredReports`).
     */
    case deferredNoSession
    /**
     * Transport failure (or a non-terminal `pending` answer) survived the
     * bounded in-session retries. The JWS stays persisted and the transaction
     * stays unfinished; the next launch (or restore pass, or login) retries.
     */
    case transientFailure
    /**
     * Another path is reporting this same transaction right now (e.g. the
     * launch sweep raced a restore pass). No-op for this caller; the in-flight
     * pass owns finishing.
     */
    case alreadyInFlight
}

/**
 * The proof of one current entitlement (a verified, unrevoked transaction from
 * `Transaction.currentEntitlements`), for the report-only pass. It carries no
 * Transaction handle on purpose: the report-only pass never finishes.
 */
struct EntitlementProof {
    let transactionId: UInt64
    let appAccountToken: UUID?
    let jws: String
}

/**
 * The result of one entitlement scan. `foundCurrent`/`foundOther` classify
 * the entitlements by network (the restore outcome); `newlyCredited` is set
 * when the server credited a report-only proof just now, i.e. a purchase that
 * had been stranded (start the confirmation poll). `sandboxRefused` is set
 * when the server refused a reported sandbox purchase (a TestFlight build on
 * an account that is not an internal tester): the restore shows the neutral
 * line instead of "Purchase found". `retryDayMillis` is the day a refused
 * restore can succeed (`SdkPurchaseRestoreRetryDayMillis`), 0 for none.
 */
struct EntitlementScanResult {
    var foundCurrent = false
    var foundOther = false
    var newlyCredited = false
    var sandboxRefused = false
    var retryDayMillis: Int64 = 0
    var reportResults: [UInt64: PurchaseReportOutcome] = [:]
}

/**
 * Report-then-finish for StoreKit transactions (finding A1 in
 * server/UPGRADE.md §3), implementing the client contract documented in
 * sdk/purchase_report.go:
 *
 *  1. PERSIST the transaction JWS durably the moment a verified transaction
 *     arrives, BEFORE anything else.
 *  2. REPORT it via Api.VerifyAppleTransaction, retrying on transport failure
 *     with PurchaseReportBackoffMillis (bounded in-session; the store's
 *     redelivery of unfinished transactions makes cross-session retry free).
 *  3. Only after a TERMINAL status (credited / already_credited /
 *     wrong_network / invalid) call Transaction.finish() and drop the
 *     persisted proof. NEVER finish before a terminal status: a finished
 *     transaction is never redelivered, so an unreported finish is exactly
 *     the "lost webhook = money gone" dead end this exists to close.
 *
 * The report is deliberately made with whatever session api exists,
 * regardless of which network is logged in: the JWS carries its own
 * appAccountToken, and a cross-account report simply answers wrong_network
 * (the linked network is credited via the webhook/reconciler paths).
 */
@MainActor
final class PurchaseReporter {

    static let shared = PurchaseReporter()

    /**
     * How many report attempts one pass makes before giving up in-session.
     * With the sdk backoff schedule (1s, 5s, ...) three attempts cost at most
     * ~6s of waiting — acceptable inside a purchase or restore spinner. The
     * uncapped retry the sdk contract describes comes from redelivery: every
     * launch sweep / restore pass / login runs a fresh bounded pass.
     */
    private static let maxAttemptsPerPass = 3

    private static let pendingReportsKey = "ur.pendingPurchaseReports"

    /**
     * Transaction ids of current entitlements whose report-only pass already
     * reached a terminal answer, so the launch scan reports each entitlement
     * once rather than on every launch (the verify endpoint is rate limited
     * per account). A restore pass reports regardless.
     *
     * The record is kept per generation of the server's crediting rules
     * (`SdkPurchaseReportGeneration`). When the sdk's generation moves, the
     * server credits proofs it answered invalid before, so the next scan
     * reports every current entitlement once more under the new record.
     * Generation 2 (owner 2026-12-08): a family member's shared copy of a
     * subscription ("Give family members Pro") and an offer-code purchase
     * Apple charged outside the welcome offer's rules ("Yes, credit every paid
     * one"), which builds before it recorded as reported on `invalid`.
     */
    static let reportedEntitlementsKey = PurchaseReporter.reportedEntitlementsRecordKey(generation: SdkPurchaseReportGeneration)

    /// The record of a generation. Generation 1 is the record kept before
    /// generations, under the bare key.
    nonisolated static func reportedEntitlementsRecordKey(generation: Int32) -> String {
        let key = "ur.reportedEntitlementTransactionIds"
        return generation <= 1 ? key : "\(key).generation\(generation)"
    }

    /// Bounds the reported-entitlement record (one id per renewal period).
    private static let maxReportedEntitlements = 64

    /**
     * The durable record: everything needed to re-report after a crash, even
     * if StoreKit's own redelivery is delayed or the transaction was finished
     * but the clear was lost.
     */
    private struct PendingPurchaseReport: Codable {
        let transactionId: UInt64
        let jws: String
        var attemptCount: Int
        let firstSeen: Date
    }

    /// One report attempt of a transaction JWS against the verify endpoint.
    typealias Verify = @MainActor (_ jws: String) async -> ReportAttemptResult

    /**
     * Returns the verify call for the current session, or nil when no session
     * exists. Reporting requires a session (the verify endpoint is
     * session-authed); an api whose byJwt is empty is "no session".
     */
    private var verifyProvider: (@MainActor () -> Verify?)?

    private let defaults: UserDefaults
    private let sleepMillis: @MainActor (Int64) async -> Void

    private var inFlight: Set<UInt64> = []
    // report-only passes keep their own set, so a scan never makes the
    // report-then-finish path answer alreadyInFlight (and skip its finish)
    private var entitlementInFlight: Set<UInt64> = []

    private var pending: [UInt64: PendingPurchaseReport]
    private var reportedEntitlements: [UInt64]

    private convenience init() {
        self.init(defaults: .standard, sleepMillis: { millis in
            try? await Task.sleep(nanoseconds: UInt64(millis) * 1_000_000)
        })
    }

    /// Tests inject their own defaults suite and an instant sleep.
    init(defaults: UserDefaults, sleepMillis: @escaping @MainActor (Int64) async -> Void) {
        self.defaults = defaults
        self.sleepMillis = sleepMillis
        pending = Self.loadPersisted(defaults: defaults)
        reportedEntitlements = defaults.array(forKey: Self.reportedEntitlementsKey)?
            .compactMap { ($0 as? NSNumber)?.uint64Value } ?? []
        // an earlier generation's record answers for rules the server no
        // longer applies
        for generation in Int32(1)..<SdkPurchaseReportGeneration {
            defaults.removeObject(forKey: Self.reportedEntitlementsRecordKey(generation: generation))
        }
    }

    func configure(apiProvider: @escaping @MainActor () -> SdkApi?) {
        configure(verifyProvider: {
            guard let api = apiProvider(), !api.getByJwt().isEmpty else {
                return nil
            }
            return { jws in await Self.reportOnce(api: api, jws: jws) }
        })
    }

    func configure(verifyProvider: @escaping @MainActor () -> Verify?) {
        self.verifyProvider = verifyProvider
    }

    /**
     * The full contract for one delivered transaction: persist → report until
     * terminal (bounded in-session) → finish → clear. Every delivery path
     * (Transaction.updates, the launch sweep of Transaction.unfinished, the
     * direct purchase() result, restorePurchases) funnels here via
     * `AppStoreTransactionMonitor.process`.
     */
    func reportAndFinish(transaction: Transaction, jws: String) async -> PurchaseReportOutcome {
        let transactionId = transaction.id

        // 1. persist BEFORE anything else, so process death loses nothing
        persist(transactionId: transactionId, jws: jws)

        guard !inFlight.contains(transactionId) else {
            return .alreadyInFlight
        }
        inFlight.insert(transactionId)
        defer { inFlight.remove(transactionId) }

        // 2. report until terminal
        let reportOutcome = await reportUntilTerminal(transactionId: transactionId, jws: jws)

        switch reportOutcome {
        case .credited, .wrongNetwork, .invalid, .sandboxPurchase:
            // 3. only THEN finish and drop the proof
            await transaction.finish()
            clearPersisted(transactionId: transactionId)
        case .deferredNoSession, .transientFailure, .alreadyInFlight:
            // NOT finished: StoreKit keeps redelivering (crash recovery), and
            // the persisted JWS keeps the report retryable even without a
            // redelivery.
            break
        }

        return reportOutcome
    }

    /**
     * Crash recovery for the persisted half: re-report any proof that never
     * reached a terminal status. There is no Transaction handle here, so this
     * only reports and clears — finishing is owned by StoreKit's redelivery of
     * the (still unfinished) transaction through the monitor, which will get a
     * fast `already_credited` and finish. This also cleans up the
     * finished-but-clear-lost crash window: the re-report answers terminal and
     * the entry is dropped.
     *
     * Called from the monitor at launch and whenever a session appears.
     */
    func retryPersistedReports() async {
        for report in pending.values {
            guard !inFlight.contains(report.transactionId) else {
                continue
            }
            inFlight.insert(report.transactionId)
            defer { inFlight.remove(report.transactionId) }

            let outcome = await reportUntilTerminal(
                transactionId: report.transactionId,
                jws: report.jws
            )
            switch outcome {
            case .credited, .wrongNetwork, .invalid, .sandboxPurchase:
                clearPersisted(transactionId: report.transactionId)
            case .deferredNoSession:
                // no session for this one means no session for the rest
                return
            case .transientFailure, .alreadyInFlight:
                break
            }
        }
    }

    // MARK: report-only (current entitlements)

    /**
     * Report-only for current entitlements: report every verified entitlement
     * purchased under `networkId` (appAccountToken matches) or carrying no
     * appAccountToken at all, and never finish anything.
     *
     * The report-then-finish contract above only covers transactions StoreKit
     * still redelivers. A transaction finished before any server contact (the
     * pre-reorder builds), whose first webhook was lost, is never redelivered
     * and the reconciler cannot see it either, so its only remaining proof is
     * the entitlement StoreKit keeps listing. Reporting that proof lets the
     * server credit it. An entitlement is usually already finished, so there is
     * nothing to finish; one that is still unfinished stays owned by
     * `reportAndFinish` through redelivery.
     *
     * An entitlement without a token was bought in Apple's sheets or the App
     * Store: an offer code redeemed through the redeem sheet or link, a
     * subscription bought there (or a renewal of one), or a family member's
     * shared copy. Only the server can tell whose it is: it binds the
     * subscription to the session network and credits it (an offer code Apple
     * charged whatever the welcome offer's rules say, "Yes, credit every paid
     * one"), grants Pro for a family member's copy as a family grant, not a
     * sale ("Give family members Pro"; owner 2026-12-08), and answers
     * wrong_network when the subscription or the family copy is bound to
     * another network. Builds before the binding finished such a purchase on
     * `invalid`, so this scan is its only remaining proof. It counts as this
     * network's only when the server credits it here.
     *
     * An entitlement under another network is reported only by a
     * user-triggered restore (`force`). When that network's account was
     * deleted, the server moves the subscription to this network and credits
     * it here (server apple_subscription_move_controller.go; owner 2026-11-17,
     * "Restore moves it."; support inbox 2489), so it counts as this
     * network's when the server credits it. Otherwise the server answers
     * wrong_network, and the purchase stays the other account's. A launch or
     * sign-in scan does not report it: it would only ask the same question
     * again.
     *
     * Each entitlement is reported once per generation of the server's
     * crediting rules (see `reportedEntitlementsKey`) unless `force` is set,
     * which a user-triggered restore uses.
     */
    func reportEntitlements(
        _ entitlements: [EntitlementProof],
        networkId: UUID?,
        force: Bool
    ) async -> EntitlementScanResult {
        var scan = EntitlementScanResult()
        var noSession = false
        for entitlement in entitlements {
            guard let networkId else {
                scan.foundOther = true
                continue
            }
            let unbound = entitlement.appAccountToken == nil
            // bought for another network: reported only by a restore, which
            // the server answers by moving it here when that account is deleted
            let otherNetwork = !unbound && entitlement.appAccountToken != networkId
            if otherNetwork && !force {
                scan.foundOther = true
                continue
            }
            if !unbound && !otherNetwork {
                scan.foundCurrent = true
            }

            let transactionId = entitlement.transactionId
            if noSession || (!force && reportedEntitlements.contains(transactionId)) {
                if unbound || otherNetwork {
                    // not reported now: whose it is stays unknown
                    scan.foundOther = true
                }
                continue
            }
            guard !entitlementInFlight.contains(transactionId) else {
                continue
            }
            entitlementInFlight.insert(transactionId)
            defer { entitlementInFlight.remove(transactionId) }

            let result = await reportUntilTerminalResult(
                transactionId: transactionId,
                jws: entitlement.jws
            )
            scan.reportResults[transactionId] = result.outcome
            if unbound || otherNetwork {
                switch result {
                case .credited, .alreadyCredited:
                    // the server credited it to this network
                    scan.foundCurrent = true
                default:
                    scan.foundOther = true
                }
            }
            if case .wrongNetwork(let retryDayMillis) = result {
                scan.retryDayMillis = SdkPurchaseRestoreEarlierRetryDayMillis(scan.retryDayMillis, retryDayMillis)
            }
            switch result {
            case .credited:
                scan.newlyCredited = true
                recordReportedEntitlement(transactionId)
            case .sandboxPurchase:
                scan.sandboxRefused = true
                recordReportedEntitlement(transactionId)
            case .alreadyCredited, .wrongNetwork, .invalid:
                recordReportedEntitlement(transactionId)
            case .deferredNoSession:
                // no session for this one means no session for the rest; keep
                // classifying, and the next scan reports them
                noSession = true
            case .transientFailure:
                // not recorded: the next scan reports it again
                break
            }
        }
        return scan
    }

    private func recordReportedEntitlement(_ transactionId: UInt64) {
        guard !reportedEntitlements.contains(transactionId) else {
            return
        }
        reportedEntitlements.append(transactionId)
        if Self.maxReportedEntitlements < reportedEntitlements.count {
            reportedEntitlements.removeFirst(reportedEntitlements.count - Self.maxReportedEntitlements)
        }
        defaults.set(
            reportedEntitlements.map { NSNumber(value: $0) },
            forKey: Self.reportedEntitlementsKey
        )
    }

    /**
     * The network a `credited` answer from `reportAndFinish` was credited to.
     * The server answers credited only for the session network, so a
     * transaction with an appAccountToken was credited to that token. One
     * without (an offer-code redemption) was credited to the session network
     * the report was made with; when the session changed during the report
     * that cannot be told, and nil keeps every network's confirmation poll
     * from starting on it.
     */
    nonisolated static func creditedNetworkId(
        appAccountToken: UUID?,
        sessionBefore: UUID?,
        sessionAfter: UUID?
    ) -> UUID? {
        if let appAccountToken {
            return appAccountToken
        }
        guard let sessionBefore, sessionBefore == sessionAfter else {
            return nil
        }
        return sessionBefore
    }

    // MARK: report loop

    enum ReportAttemptResult {
        case status(String)
        /// wrong_network, naming the day a restore can succeed
        /// (`SdkPurchaseRestoreRetryDayMillis`)
        case wrongNetworkUntil(dayMillis: Int64)
        /// invalid, naming a refused sandbox purchase (`SdkIsSandboxPurchaseRefusal`)
        case sandboxPurchaseRefused
        case transportFailure
    }

    /// A terminal server answer, or why the pass stopped short of one.
    private enum ReportResult {
        case credited
        case alreadyCredited
        case wrongNetwork(retryDayMillis: Int64)
        case invalid
        case sandboxPurchase
        case deferredNoSession
        case transientFailure

        var outcome: PurchaseReportOutcome {
            switch self {
            case .credited, .alreadyCredited: return .credited
            case .wrongNetwork: return .wrongNetwork
            case .invalid: return .invalid
            case .sandboxPurchase: return .sandboxPurchase
            case .deferredNoSession: return .deferredNoSession
            case .transientFailure: return .transientFailure
            }
        }
    }

    private func reportUntilTerminal(
        transactionId: UInt64,
        jws: String
    ) async -> PurchaseReportOutcome {
        return await reportUntilTerminalResult(transactionId: transactionId, jws: jws).outcome
    }

    private func reportUntilTerminalResult(
        transactionId: UInt64,
        jws: String
    ) async -> ReportResult {
        var attempt = 0
        while true {
            guard let verify = verifyProvider?() else {
                // the verify endpoint is session-authed; without a session the
                // report can only fail. Keep the proof and wait for
                // retryDeferredReports / the next launch.
                return .deferredNoSession
            }

            let result = await verify(jws)

            switch result {
            case .status(let status) where SdkIsPurchaseReportTerminal(status):
                switch status {
                case SdkPurchaseReportStatusCredited:
                    return .credited
                case SdkPurchaseReportStatusAlreadyCredited:
                    return .alreadyCredited
                case SdkPurchaseReportStatusWrongNetwork:
                    return .wrongNetwork(retryDayMillis: 0)
                default:
                    return .invalid
                }
            case .wrongNetworkUntil(let dayMillis):
                return .wrongNetwork(retryDayMillis: dayMillis)
            case .sandboxPurchaseRefused:
                return .sandboxPurchase
            case .status, .transportFailure:
                // transport failure or `pending`: not terminal, retry with the
                // sdk backoff schedule — bounded per pass, unbounded across
                // passes (redelivery)
                attempt += 1
                incrementPersistedAttempt(transactionId: transactionId)
                if Self.maxAttemptsPerPass <= attempt {
                    return .transientFailure
                }
                let backoffMillis = SdkPurchaseReportBackoffMillis(Int32(attempt - 1))
                await sleepMillis(backoffMillis)
            }
        }
    }

    private static func reportOnce(api: SdkApi, jws: String) async -> ReportAttemptResult {
        let args = SdkVerifyAppleTransactionArgs()
        args.signedTransaction = jws

        return await withCheckedContinuation { continuation in
            let callback = VerifyAppleTransactionCallback { result, err in
                if err != nil {
                    continuation.resume(returning: .transportFailure)
                    return
                }
                guard let status = result?.status, !status.isEmpty else {
                    continuation.resume(returning: .transportFailure)
                    return
                }
                // the refusal's code, never its message text
                if SdkIsSandboxPurchaseRefusal(result) {
                    continuation.resume(returning: .sandboxPurchaseRefused)
                    return
                }
                let retryDayMillis = SdkPurchaseRestoreRetryDayMillis(result)
                if 0 < retryDayMillis {
                    continuation.resume(returning: .wrongNetworkUntil(dayMillis: retryDayMillis))
                    return
                }
                continuation.resume(returning: .status(status))
            }
            api.verifyAppleTransaction(args, callback: callback)
        }
    }

    // MARK: persistence (UserDefaults, keyed by transaction id)

    private func persist(transactionId: UInt64, jws: String) {
        if let existing = pending[transactionId], existing.jws == jws {
            // already persisted (a redelivery); keep the original record
            return
        }
        pending[transactionId] = PendingPurchaseReport(
            transactionId: transactionId,
            jws: jws,
            attemptCount: 0,
            firstSeen: Date()
        )
        save()
    }

    private func clearPersisted(transactionId: UInt64) {
        guard pending.removeValue(forKey: transactionId) != nil else {
            return
        }
        save()
    }

    private func incrementPersistedAttempt(transactionId: UInt64) {
        guard var report = pending[transactionId] else {
            return
        }
        report.attemptCount += 1
        pending[transactionId] = report
        save()
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Array(pending.values))
            defaults.set(data, forKey: Self.pendingReportsKey)
        } catch {
            print("[PurchaseReporter] failed to persist pending reports: \(error)")
        }
    }

    private static func loadPersisted(defaults: UserDefaults) -> [UInt64: PendingPurchaseReport] {
        guard let data = defaults.data(forKey: pendingReportsKey) else {
            return [:]
        }
        do {
            let reports = try JSONDecoder().decode([PendingPurchaseReport].self, from: data)
            return Dictionary(uniqueKeysWithValues: reports.map { ($0.transactionId, $0) })
        } catch {
            print("[PurchaseReporter] failed to load pending reports: \(error)")
            return [:]
        }
    }
}

private class VerifyAppleTransactionCallback: SdkCallback<
    SdkVerifyStorePurchaseResult, SdkVerifyAppleTransactionCallbackProtocol
>, SdkVerifyAppleTransactionCallbackProtocol
{
    func result(_ result: SdkVerifyStorePurchaseResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

#endif
