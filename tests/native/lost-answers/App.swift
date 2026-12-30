import Foundation
import URnetworkSdk

// The parts of the app that the models under test use and that these tests
// don't judge.

enum CreateNetworkView {}
enum CreateNetworkInstantView {}

struct NetworkLoginRequest {
    let isCurrent = true
}

struct VerifySendNotice {}

struct SignInRefusedError: Error {
    let message: String
}

struct SessionLimitReachedError {
    static func message(for error: Error) -> String? { nil }
}

enum BittensorWallet {
    static func signatureMismatchText(walletId: String?) -> String? { nil }
}

enum NetworkCreateError: Error, Equatable {
    case refused(message: String)
    case signatureMismatch(message: String)
    case sessionLimitReached
}

enum LoginNetworkResult {
    case successWithJwt(String)
    case successWithVerificationRequired(VerifySendNotice)
    case failure(Error)
}

func signInRefusalText(_ message: String) -> String? { message.isEmpty ? nil : message }

func signInFailureText(_ error: Error, generic: String) -> String {
    if case NetworkCreateError.refused(let message) = error { return message }
    return generic
}

@MainActor
final class ReferralCodeEntry {
    var code = ""
    init(entry: String?) {}
    var createCode: String? { code.isEmpty ? nil : code }
    func checkNow() {}
}

var failures = 0

func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    if !ok {
        failures += 1
        print("WRONG: \(what())")
    }
}

func pause(_ millis: UInt64) async {
    try? await Task.sleep(nanoseconds: millis * 1_000_000)
}

/// Waits for `done` however busy the machine is; what stays undone is left to
/// the check that follows.
@MainActor
func until(_ done: () -> Bool) async {
    for _ in 0..<2000 where !done() {
        await pause(5)
    }
}

/// A server's answers, which come when the test says so.
@MainActor
final class Gate {
    private(set) var asked = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func answer() async {
        asked += 1
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        let answers = waiting
        waiting = []
        answers.forEach { $0.resume() }
    }
}

func finish() -> Never {
    print(failures == 0 ? "lost answers: all right" : "lost answers: \(failures) wrong")
    exit(failures == 0 ? 0 : 1)
}

struct NotAsked: Error {}

protocol UrApiServiceProtocol {
    func newReferralCodeEntry() -> String?
    func authLogin(_ args: SdkAuthLoginArgs) async throws -> AuthLoginResult
    func createNetwork(_ args: SdkNetworkCreateArgs) async throws -> LoginNetworkResult
    func createInstantAccount(referralCode: String?, productUpdatesOptOut: Bool) async throws -> (jwt: String, seedphrase: String)
    func pendingSignUp(seedphrase: Bool) -> SdkPendingSignUp?
    func authEmailChange(newEmail: String) async -> SdkAuthEmailChangeRecheck?
    func authEmailChangeConfirm(currentCode: String, newCode: String, newEmail: String) async -> SdkAuthEmailChangeConfirmRecheck?
    func authEmailChangeCancel() async -> (result: SdkAuthEmailChangeCancelResult?, err: Error?)
    func networkUser() async throws -> SdkNetworkUser
    func generateSeedphrase() async throws -> SdkGenerateSeedphraseResult
    func regenerateSeedphrase() async throws -> SdkRegenerateSeedphraseResult
    func getNetworkClients() async throws -> SdkNetworkClientsResult
    func deviceSetName(deviceId: SdkId, deviceName: String) async throws
    func deleteAccount() async throws -> SdkNetworkDeleteResult
    func removeAuth(authType: String) async throws -> SdkRemoveAuthResult
    func openAccountDeletionViewController() -> SdkAccountDeletionViewController?
}

// a test's server answers the calls that it is about
extension UrApiServiceProtocol {
    func newReferralCodeEntry() -> String? { nil }
    func authLogin(_ args: SdkAuthLoginArgs) async throws -> AuthLoginResult { throw NotAsked() }
    func createNetwork(_ args: SdkNetworkCreateArgs) async throws -> LoginNetworkResult { throw NotAsked() }
    func createInstantAccount(referralCode: String?, productUpdatesOptOut: Bool) async throws -> (jwt: String, seedphrase: String) { throw NotAsked() }
    func pendingSignUp(seedphrase: Bool) -> SdkPendingSignUp? { nil }
    func authEmailChange(newEmail: String) async -> SdkAuthEmailChangeRecheck? { nil }
    func authEmailChangeConfirm(currentCode: String, newCode: String, newEmail: String) async -> SdkAuthEmailChangeConfirmRecheck? { nil }
    func authEmailChangeCancel() async -> (result: SdkAuthEmailChangeCancelResult?, err: Error?) { (nil, nil) }
    func networkUser() async throws -> SdkNetworkUser { throw NotAsked() }
    func generateSeedphrase() async throws -> SdkGenerateSeedphraseResult { throw NotAsked() }
    func regenerateSeedphrase() async throws -> SdkRegenerateSeedphraseResult { throw NotAsked() }
    func getNetworkClients() async throws -> SdkNetworkClientsResult { throw NotAsked() }
    func deviceSetName(deviceId: SdkId, deviceName: String) async throws { throw NotAsked() }
    func deleteAccount() async throws -> SdkNetworkDeleteResult { throw NotAsked() }
    func removeAuth(authType: String) async throws -> SdkRemoveAuthResult { throw NotAsked() }
    func openAccountDeletionViewController() -> SdkAccountDeletionViewController? { nil }
}
