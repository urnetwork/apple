//
//  TunnelKeychain.swift
//  URnetwork
//

import Foundation
import Security
import CryptoKit
import URnetworkSdk

// The tunnel's credentials in the app's keychain: the rpc session the app and
// the extension authenticate their rpc with (RpcSessionStore) and the shared
// restart credential the extension starts from (SharedTunnelJwtStore). A
// keychain call is an xpc round trip to securityd, which can take seconds:
// securityd busy, a read before the first unlock after a restart, the macOS
// login keychain locked or being repaired. Made on the main actor, these calls
// froze the app as its sdk calls did at launch (factury crash/ios ROOT-CAUSES
// I2): the rpc session was read, made and saved there at each start and
// connect, the restart credential written and read at every launch, jwt
// refresh and connect, and both cleared there at a sign-out. They run on the
// keychain queue now (TunnelKeychain), and the main actor keeps only what they
// answer (RpcSessionKeeper). Outside the stores, only code the keychain queue
// runs calls them (test-main-actor-keychain_test.go).

/**
 * The one serial queue the tunnel credentials' keychain calls run on, never
 * the main actor. One queue keeps the calls in the order the app makes them,
 * as when they ran on the main actor: a sign-out's clears before the next
 * sign-in's reads and writes, a confirmation before a later removal of the
 * same session. The main actor hands a call over with `perform`, whose answer
 * lands back on the main actor in the order the calls were queued, or with
 * `enqueue` when nothing waits for it; code already off the main actor (the
 * device's bring-up) waits its turn with `performAndWait`. The keychain items
 * are the process's, and so is the queue.
 */
enum TunnelKeychain {
    static let queue = DispatchQueue(label: "network.ur.tunnel-keychain", qos: .userInitiated)

    /// Runs `work` on the queue, after the calls queued so far, then `apply`
    /// with its answer on the main actor.
    static func perform<Value>(
        _ work: @escaping @Sendable () -> Value,
        then apply: @escaping @MainActor (Value) -> Void
    ) {
        let call = TunnelKeychainCall(work: work, apply: apply)
        queue.async {
            call.run()
        }
    }

    /// Runs `work` on the queue, after the calls queued so far; nothing
    /// waits for it.
    static func enqueue(_ work: @escaping @Sendable () -> Void) {
        queue.async(execute: work)
    }

    /// Runs `work` in the queue's order, after the calls queued so far, and
    /// returns its answer: for code off the main actor that needs the answer
    /// to go on (the device's bring-up). `work` runs on the caller's thread,
    /// as a sync on a queue does, so never on the main actor, which would
    /// wait on securityd again.
    static func performAndWait<Value>(_ work: () -> Value) -> Value {
        queue.sync(execute: work)
    }
}

/// A call handed to the keychain queue, whose answer goes back to the main
/// actor. Unchecked, as DeviceReadWork: `work` touches only the keychain and
/// what it captured, its answer is the caller's alone, and `apply` runs only
/// on the main actor.
private struct TunnelKeychainCall<Value>: @unchecked Sendable {
    let work: @Sendable () -> Value
    let apply: @MainActor (Value) -> Void

    func run() {
        let answer = TunnelKeychainAnswer(value: work(), apply: apply)
        DispatchQueue.main.async {
            answer.run()
        }
    }
}

/// A call's answer, applied on the main actor.
private struct TunnelKeychainAnswer<Value>: @unchecked Sendable {
    let value: Value
    let apply: @MainActor (Value) -> Void

    @MainActor
    func run() {
        apply(value)
    }
}

// RpcSession is the per-vpn-session rpc transport material: the self-signed
// client cert (pinned by the app), the server cert+key (presented by the
// extension), and the loopback host/port the extension listens on.
// The PEM values are opaque strings produced by the SDK; the app stores and
// forwards them verbatim and never manipulates the material itself.
struct RpcSession: Codable, Equatable {
    let clientPem: String       // client cert + private key (app presents; stays in app)
    let clientCertPem: String   // client cert only (public; sent to the extension to pin)
    let serverPem: String       // server cert + private key (sent to the extension to present)
    let serverCertPem: String   // server cert only (public; the app pins)
    let host: String
    let port: Int

    var hostPort: String { "\(host):\(port)" }

    var validationError: String? {
        guard !clientPem.isEmpty else { return "client PEM is empty" }
        guard !clientCertPem.isEmpty else { return "client certificate PEM is empty" }
        guard !serverPem.isEmpty else { return "server PEM is empty" }
        guard !serverCertPem.isEmpty else { return "server certificate PEM is empty" }
        guard host == "127.0.0.1" else { return "RPC host is not IPv4 loopback" }
        guard (1...65_535).contains(port) else { return "RPC port is out of range" }
        return nil
    }
}

enum RpcSessionPersistenceState: String, Codable {
    case pending
    case confirmed
}

struct RpcSessionEnvelope: Codable, Equatable {
    static let currentVersion = 1

    let version: Int
    let state: RpcSessionPersistenceState
    let session: RpcSession

    init(
        state: RpcSessionPersistenceState,
        session: RpcSession,
        version: Int = currentVersion
    ) {
        self.version = version
        self.state = state
        self.session = session
    }
}

enum RpcSessionStoreLoadResult: Equatable {
    case missing
    case pending(RpcSession)
    case confirmed(RpcSession)
    case corrupt(String)
    case unavailable(String)

    var session: RpcSession? {
        switch self {
        case .pending(let session), .confirmed(let session):
            return session
        case .missing, .corrupt, .unavailable:
            return nil
        }
    }
}

// RpcSessionStore keeps private RPC identity material in the data-protection
// keychain. The versioned envelope distinguishes a transaction written before
// the tunnel starts (pending) from material that completed an authenticated RPC
// sync (confirmed). A one-time migration imports the former UserDefaults value
// as confirmed because that legacy store was written only after connection.
// Its keychain calls run on the keychain queue only (TunnelKeychain).
enum RpcSessionStore {
    private static let legacyDefaultsKey = "network.ur.rpcSessionLastGood"
    private static let keychainService = "network.ur.rpc-session"
    private static let keychainAccount = "device-rpc-session"

    /// A session for a start, and how it is saved.
    typealias Prepared = (session: RpcSession, state: RpcSessionPersistenceState)

    /// The last session saved, else fresh mTLS material on a random listen
    /// port, saved as pending; nil when the storage is unavailable or the
    /// material cannot be made. Keychain i/o and key generation, so on the
    /// keychain queue, where the key generation costs nothing visible either.
    static func loadOrCreate() -> Prepared? {
        switch loadResult() {
        case .confirmed(let session):
            return (session: session, state: .confirmed)
        case .pending(let session):
            return (session: session, state: .pending)
        case .missing:
            break
        case .corrupt(let reason):
            print("[VPNManager]discarding corrupt RPC session: \(reason)")
            clear()
        case .unavailable(let reason):
            print("[VPNManager]RPC session storage unavailable: \(reason)")
            return nil
        }

        var err: NSError?
        guard let keyMaterial = SdkGenerateDeviceRpcKeyMaterial(&err), err == nil else {
            return nil
        }
        // the getters return non-optional strings (Go string); validate non-empty
        let clientPem = keyMaterial.getClientPem()
        let clientCertPem = keyMaterial.getClientCertPem()
        let serverPem = keyMaterial.getServerPem()
        let serverCertPem = keyMaterial.getServerCertPem()
        guard !clientPem.isEmpty, !clientCertPem.isEmpty, !serverPem.isEmpty, !serverCertPem.isEmpty else {
            return nil
        }
        let session = RpcSession(
            clientPem: clientPem,
            clientCertPem: clientCertPem,
            serverPem: serverPem,
            serverCertPem: serverCertPem,
            host: "127.0.0.1",
            port: Int.random(in: 12000...12100)
        )
        guard save(session, state: .pending) else {
            print("[VPNManager]failed to persist pending RPC session")
            return nil
        }
        return (session: session, state: .pending)
    }

    static func decode(_ data: Data) -> RpcSessionStoreLoadResult {
        do {
            let envelope = try JSONDecoder().decode(RpcSessionEnvelope.self, from: data)
            guard envelope.version == RpcSessionEnvelope.currentVersion else {
                return .corrupt("unsupported version \(envelope.version)")
            }
            if let validationError = envelope.session.validationError {
                return .corrupt("invalid session: \(validationError)")
            }
            switch envelope.state {
            case .pending:
                return .pending(envelope.session)
            case .confirmed:
                return .confirmed(envelope.session)
            }
        } catch {
            return .corrupt("decode failed: \(error.localizedDescription)")
        }
    }

    static func encode(
        _ session: RpcSession,
        state: RpcSessionPersistenceState
    ) -> Data? {
        guard session.validationError == nil else { return nil }
        return try? JSONEncoder().encode(
            RpcSessionEnvelope(state: state, session: session)
        )
    }

    static func loadResult() -> RpcSessionStoreLoadResult {
        switch readKeychainData(account: keychainAccount) {
        case .success(.some(let data)):
            return decode(data)
        case .success(.none):
            return migrateLegacySession()
        case .failure(let error):
            return .unavailable(error.localizedDescription)
        }
    }

    @discardableResult
    static func save(
        _ session: RpcSession,
        state: RpcSessionPersistenceState
    ) -> Bool {
        guard let data = encode(session, state: state) else {
            return false
        }
        switch writeKeychainData(data, account: keychainAccount) {
        case .success:
            return true
        case .failure(let error):
            print("[RpcSessionStore]keychain write failed: \(error.localizedDescription)")
            return false
        }
    }

    static func clearPending(_ session: RpcSession) {
        guard case .pending(let storedSession) = loadResult(),
              storedSession == session else {
            return
        }
        clear()
    }

    static func clear() {
        let query = keychainIdentityQuery(account: keychainAccount)
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            print("[RpcSessionStore]keychain delete failed: \(status)")
        }
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
    }

    private static func migrateLegacySession() -> RpcSessionStoreLoadResult {
        guard let data = UserDefaults.standard.data(forKey: legacyDefaultsKey) else {
            return .missing
        }
        let session: RpcSession
        do {
            session = try JSONDecoder().decode(RpcSession.self, from: data)
        } catch {
            return .corrupt("legacy decode failed: \(error.localizedDescription)")
        }
        if let validationError = session.validationError {
            return .corrupt("invalid legacy session: \(validationError)")
        }
        guard save(session, state: .confirmed) else {
            return .unavailable("failed to migrate legacy RPC session")
        }
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
        return .confirmed(session)
    }

    #if DEBUG
    static func testingLoadResult(account: String) -> RpcSessionStoreLoadResult {
        switch readKeychainData(account: account) {
        case .success(.some(let data)):
            return decode(data)
        case .success(.none):
            return .missing
        case .failure(let error):
            return .unavailable(error.localizedDescription)
        }
    }

    @discardableResult
    static func testingSave(
        _ session: RpcSession,
        state: RpcSessionPersistenceState,
        account: String
    ) -> Bool {
        guard let data = encode(session, state: state) else { return false }
        if case .success = writeKeychainData(data, account: account) {
            return true
        }
        return false
    }

    static func testingClear(account: String) {
        _ = SecItemDelete(
            keychainIdentityQuery(account: account) as CFDictionary
        )
    }
    #endif

    private static func keychainIdentityQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
    }

    private static func readKeychainData(account: String) -> Result<Data?, Error> {
        var query = keychainIdentityQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                return .failure(makeKeychainError(errSecDecode))
            }
            return .success(data)
        case errSecItemNotFound:
            return .success(nil)
        default:
            return .failure(makeKeychainError(status))
        }
    }

    private static func writeKeychainData(
        _ data: Data,
        account: String
    ) -> Result<Void, Error> {
        let query = keychainIdentityQuery(account: account)
        let update: [String: Any] = [
            kSecValueData as String: data,
        ]
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            update as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return .success(())
        }
        guard updateStatus == errSecItemNotFound else {
            return .failure(makeKeychainError(updateStatus))
        }

        var add = query
        for (key, value) in update {
            add[key] = value
        }
        add[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            return .failure(makeKeychainError(addStatus))
        }
        return .success(())
    }

    private static func makeKeychainError(_ status: OSStatus) -> NSError {
        NSError(
            domain: NSOSStatusErrorDomain,
            code: Int(status),
            userInfo: [
                NSLocalizedDescriptionKey:
                    SecCopyErrorMessageString(status, nil) as String? ??
                    "Keychain error \(status)",
            ]
        )
    }
}

// The Network Extension can be relaunched by the OS without the app. A token
// captured in providerConfiguration therefore cannot be the sole durable
// credential: SDK rotation in either process would leave that snapshot stale.
// This envelope is shared only between network.ur and network.ur.extension via
// their dedicated Keychain access group, and is accepted only for the exact
// DeviceLocal instance encoded in the installed tunnel profile. The app's
// SharedTunnelJwtStore calls the keychain on the keychain queue only
// (TunnelKeychain); the extension has its own copy.
struct SharedTunnelJwtEnvelope: Codable, Equatable {
    static let currentVersion = 2

    let version: Int
    let instanceId: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?

    init(
        instanceId: String,
        byJwt: String,
        version: Int = currentVersion,
        issuedAt: Int64? = nil,
        expiresAt: Int64? = nil
    ) {
        self.version = version
        self.instanceId = instanceId
        self.byJwt = byJwt
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
    }
}

private struct LegacySharedTunnelJwtEnvelope: Codable {
    let version: Int
    let instanceId: String
    let byJwt: String
}

struct SharedTunnelJwtCandidate: Equatable {
    let account: String
    let instanceId: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?
}

enum SharedTunnelJwtStore {
    private static let service = "network.ur.shared-tunnel-jwt"
    private static let accountPrefix = "v2-"
    private static let accessGroupInfoKey = "URSharedKeychainAccessGroup"
    private static let retainedTokensPerInstance = 3

    static func encode(byJwt: String, instanceId: String) -> Data? {
        guard !byJwt.isEmpty, !instanceId.isEmpty else { return nil }
        let claims = jwtDates(byJwt)
        return try? JSONEncoder().encode(
            SharedTunnelJwtEnvelope(
                instanceId: instanceId,
                byJwt: byJwt,
                issuedAt: claims.issuedAt,
                expiresAt: claims.expiresAt
            )
        )
    }

    static func decode(_ data: Data, expectedInstanceId: String) -> String? {
        candidate(
            data: data,
            account: "decode",
            expectedInstanceId: expectedInstanceId
        )?.byJwt
    }

    @discardableResult
    static func save(byJwt: String, instanceId: String) -> Bool {
        guard let data = encode(byJwt: byJwt, instanceId: instanceId),
              let account = account(byJwt: byJwt, instanceId: instanceId),
              var query = keychainIdentityQuery(account: account) else {
            return false
        }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            print("[SharedTunnelJwtStore]keychain add failed: \(status)")
            return false
        }
        prune(expectedInstanceId: instanceId)
        return true
    }

    static func load(expectedInstanceId: String) -> String? {
        freshest(
            loadCandidates(expectedInstanceId: expectedInstanceId)
        )?.byJwt
    }

    // Every token is an immutable item. If app and extension refresh at the
    // same time, a delayed write can add an older token but cannot overwrite
    // the newer one; readers deterministically select by JWT iat/exp.
    static func seedIfMissing(byJwt: String, instanceId: String) -> String? {
        guard save(byJwt: byJwt, instanceId: instanceId) else { return nil }
        return load(expectedInstanceId: instanceId)
    }

    static func clear() {
        guard let query = keychainIdentityQuery() else { return }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            print("[SharedTunnelJwtStore]keychain delete failed: \(status)")
        }
    }

    static func remove(expectedInstanceId: String) {
        for candidate in loadCandidates(expectedInstanceId: expectedInstanceId) {
            guard let query = keychainIdentityQuery(account: candidate.account) else {
                continue
            }
            _ = SecItemDelete(query as CFDictionary)
        }
    }

    static func freshest(
        _ candidates: [SharedTunnelJwtCandidate],
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> SharedTunnelJwtCandidate? {
        candidates.max { lhs, rhs in
            isPreferred(rhs, over: lhs, now: now)
        }
    }

    private static func isPreferred(
        _ lhs: SharedTunnelJwtCandidate,
        over rhs: SharedTunnelJwtCandidate,
        now: Int64
    ) -> Bool {
        let lhsExpired = lhs.expiresAt.map { $0 <= now } ?? false
        let rhsExpired = rhs.expiresAt.map { $0 <= now } ?? false
        if lhsExpired != rhsExpired { return !lhsExpired }

        let lhsIssuedAt = lhs.issuedAt ?? Int64.min
        let rhsIssuedAt = rhs.issuedAt ?? Int64.min
        if lhsIssuedAt != rhsIssuedAt { return lhsIssuedAt > rhsIssuedAt }

        let lhsExpiresAt = lhs.expiresAt ?? Int64.min
        let rhsExpiresAt = rhs.expiresAt ?? Int64.min
        if lhsExpiresAt != rhsExpiresAt { return lhsExpiresAt > rhsExpiresAt }

        // Tokens minted in the same second can have identical time claims.
        // The digest-backed account gives every process the same tie-breaker.
        return lhs.account > rhs.account
    }

    private static func candidate(
        data: Data,
        account: String,
        expectedInstanceId: String
    ) -> SharedTunnelJwtCandidate? {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(
            SharedTunnelJwtEnvelope.self,
            from: data
        ), envelope.version == SharedTunnelJwtEnvelope.currentVersion,
           envelope.instanceId == expectedInstanceId,
           !envelope.byJwt.isEmpty {
            return SharedTunnelJwtCandidate(
                account: account,
                instanceId: envelope.instanceId,
                byJwt: envelope.byJwt,
                issuedAt: envelope.issuedAt,
                expiresAt: envelope.expiresAt
            )
        }

        // One-time compatibility with the v1 single-slot item. New saves are
        // always v2 and therefore cannot be overwritten by this legacy slot.
        if let legacy = try? decoder.decode(
            LegacySharedTunnelJwtEnvelope.self,
            from: data
        ), legacy.version == 1,
           legacy.instanceId == expectedInstanceId,
           !legacy.byJwt.isEmpty {
            let claims = jwtDates(legacy.byJwt)
            return SharedTunnelJwtCandidate(
                account: account,
                instanceId: legacy.instanceId,
                byJwt: legacy.byJwt,
                issuedAt: claims.issuedAt,
                expiresAt: claims.expiresAt
            )
        }
        return nil
    }

    private static func loadCandidates(
        expectedInstanceId: String
    ) -> [SharedTunnelJwtCandidate] {
        guard var query = keychainIdentityQuery() else { return [] }
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return [] }

        let items: [[String: Any]]
        if let array = result as? [[String: Any]] {
            items = array
        } else if let item = result as? [String: Any] {
            items = [item]
        } else {
            return []
        }
        return items.compactMap { item in
            guard let data = item[kSecValueData as String] as? Data,
                  let account = item[kSecAttrAccount as String] as? String else {
                return nil
            }
            return candidate(
                data: data,
                account: account,
                expectedInstanceId: expectedInstanceId
            )
        }
    }

    private static func prune(expectedInstanceId: String) {
        let candidates = loadCandidates(expectedInstanceId: expectedInstanceId)
        guard candidates.count > retainedTokensPerInstance else { return }
        let keep = Set(
            candidates.sorted {
                isPreferred($0, over: $1, now: Int64(Date().timeIntervalSince1970))
            }.prefix(retainedTokensPerInstance).map(\.account)
        )
        for candidate in candidates where !keep.contains(candidate.account) {
            guard let query = keychainIdentityQuery(account: candidate.account) else {
                continue
            }
            _ = SecItemDelete(query as CFDictionary)
        }
    }

    private static func jwtDates(
        _ jwt: String
    ) -> (issuedAt: Int64?, expiresAt: Int64?) {
        let components = jwt.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count >= 2 else { return (nil, nil) }
        var payload = String(components[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = payload.count % 4
        if remainder != 0 {
            payload += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data),
              let claims = object as? [String: Any] else {
            return (nil, nil)
        }
        func int64(_ value: Any?) -> Int64? {
            if let number = value as? NSNumber { return number.int64Value }
            if let string = value as? String { return Int64(string) }
            return nil
        }
        return (int64(claims["iat"]), int64(claims["exp"]))
    }

    private static func account(byJwt: String, instanceId: String) -> String? {
        guard !byJwt.isEmpty, !instanceId.isEmpty else { return nil }
        func digest(_ value: String) -> String {
            SHA256.hash(data: Data(value.utf8)).map {
                String(format: "%02x", $0)
            }.joined()
        }
        return accountPrefix + digest(instanceId) + "-" + digest(byJwt)
    }

    private static func keychainIdentityQuery(
        account: String? = nil
    ) -> [String: Any]? {
        guard let accessGroup = Bundle.main.object(
            forInfoDictionaryKey: accessGroupInfoKey
        ) as? String, !accessGroup.isEmpty else {
            return nil
        }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessGroup as String: accessGroup,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        return query
    }
}

/**
 * The vpn manager's rpc session as the main actor knows it (VPNManager): the
 * session its starts use and how it is saved, pending until an authenticated
 * rpc connection confirms it. The keychain calls behind it run on the keychain
 * queue (TunnelKeychain) and land here: a session read or made for a start is
 * kept only while that start is still the manager's (`isCurrent`), and a
 * confirmation only while the session it confirmed is still current, so
 * nothing on its way from the keychain brings back a session the main actor
 * gave up meanwhile (discardPending) or replaces the current one.
 */
@MainActor
final class RpcSessionKeeper {
    private(set) var session: RpcSession?
    private(set) var state: RpcSessionPersistenceState?

    /// `prepared`: a session read or made off the main actor already (the
    /// macOS bring-up, VPNDeviceFollow.start).
    init(_ prepared: RpcSessionStore.Prepared? = nil) {
        session = prepared?.session
        state = prepared?.state
    }

    /// The session for a start: the current one at once, else the last one
    /// saved or fresh material saved pending, read or made on the keychain
    /// queue (RpcSessionStore.loadOrCreate). That one becomes current when it
    /// lands while `isCurrent()` holds, unless another became current
    /// meanwhile, which is answered instead. `completion` runs on the main
    /// actor, with nil when the storage is unavailable or no material can be
    /// made, and not at all once `isCurrent()` no longer holds: what was saved
    /// stays saved, and the next start reads it.
    func prepare(
        isCurrent: @escaping @MainActor () -> Bool,
        completion: @escaping @MainActor (RpcSession?) -> Void
    ) {
        if let session {
            completion(session)
            return
        }
        TunnelKeychain.perform({ RpcSessionStore.loadOrCreate() }) { [weak self] prepared in
            guard let self, isCurrent() else {
                return
            }
            if self.session == nil, let prepared {
                self.session = prepared.session
                self.state = prepared.state
            }
            completion(self.session)
        }
    }

    /// The rpc connected with `session`: it is saved confirmed on the keychain
    /// queue, and confirmed here when the write lands while it is still the
    /// current session. A failed write leaves it pending, and runs
    /// `unconfirmed` while it is still the current, unconfirmed session. A
    /// confirmed session is not written again.
    func confirm(_ session: RpcSession, unconfirmed: (@MainActor () -> Void)? = nil) {
        guard state != .confirmed else {
            return
        }
        TunnelKeychain.perform({ RpcSessionStore.save(session, state: .confirmed) }) { [weak self] saved in
            if !saved {
                print("[VPNManager]failed to persist confirmed RPC session")
            }
            guard let self, self.session == session else {
                return
            }
            guard saved else {
                if self.state != .confirmed {
                    unconfirmed?()
                }
                return
            }
            self.state = .confirmed
        }
    }

    /// A pending session that never connected, given up: it leaves the
    /// keychain if the keychain still has it pending (RpcSessionStore
    /// .clearPending, after the calls queued so far), and the next start reads
    /// or makes another.
    func discardPending(_ session: RpcSession) {
        TunnelKeychain.enqueue { RpcSessionStore.clearPending(session) }
        self.session = nil
        self.state = nil
    }
}
