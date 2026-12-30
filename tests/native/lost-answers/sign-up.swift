import Foundation
import URnetworkSdk

// The production view models of Create network and Create instant account,
// over a server that makes the account and loses its answer. The sdk's part is
// here too: it sends the waiting sign-up's request again only when the next one
// is the same, byte for byte, while the sign-up waits.

final class Server: UrApiServiceProtocol {
    /// the next requests' ends: "lost" makes the account and answers nothing
    var ends: [String] = []
    /// what the sign-in of the account's email or phone finds
    var signsIn = "password"
    /// a sign-up waits this long
    var windowMillis: Int64 = 60_000

    private(set) var bodies: [String] = []
    private(set) var signIns = 0
    private var account: String?
    private var waiting: (body: String, pending: SdkPendingSignUp)?
    private var waitsUntil = Date.distantPast

    func pendingSignUp(seedphrase: Bool) -> SdkPendingSignUp? {
        guard let waiting, Date.now < waitsUntil else { return nil }
        waiting.pending.remainingMillis = Int64(waitsUntil.timeIntervalSinceNow * 1000)
        return waiting.pending
    }

    private func answer(_ body: String, _ pending: SdkPendingSignUp) throws -> String {
        bodies.append(body)
        let resumes = pendingSignUp(seedphrase: false) != nil && waiting?.body == body
        if !resumes {
            waiting = (body, pending)
            waitsUntil = Date.now.addingTimeInterval(Double(windowMillis) / 1000)
        }
        let end = ends.isEmpty ? "answer" : ends.removeFirst()
        if end == "refused" {
            waiting = nil
            throw NetworkCreateError.refused(message: "Network name not available")
        }
        if end == "busy" {
            throw NSError(domain: SdkApiErrorKindRetryShortly, code: 503)
        }
        if account != nil, !resumes {
            waiting = nil
            throw NetworkCreateError.refused(message: "Network name not available")
        }
        account = account ?? "account \(bodies.count)"
        if end == "lost" {
            throw NSError(domain: SdkApiErrorKindOutcomeUnknown, code: 1)
        }
        waiting = nil
        return account!
    }

    func createNetwork(_ args: SdkNetworkCreateArgs) async throws -> LoginNetworkResult {
        let pending = SdkPendingSignUp()
        pending.userAuth = args.userAuth
        pending.networkName = args.networkName
        pending.referralCode = args.referralCode
        pending.productUpdatesOptOut = args.productUpdatesOptOut
        return .successWithJwt(try answer(args.body, pending))
    }

    func createInstantAccount(referralCode: String?, productUpdatesOptOut: Bool) async throws -> (jwt: String, seedphrase: String) {
        let pending = SdkPendingSignUp()
        pending.referralCode = referralCode ?? ""
        pending.productUpdatesOptOut = productUpdatesOptOut
        let jwt = try answer("\(referralCode ?? "")|\(productUpdatesOptOut)", pending)
        return (jwt, "phrase of \(jwt)")
    }

    func authLogin(_ args: SdkAuthLoginArgs) async throws -> AuthLoginResult {
        signIns += 1
        switch signsIn {
        case "password": return .promptPassword(SdkAuthLoginResult())
        case "login": return .login(account ?? "")
        case "none": return .create(args)
        default: throw NSError(domain: SdkApiErrorKindFailed, code: 1)
        }
    }
}

let unconfirmed = "We couldn't confirm your account was created. Try again"
let mayExist = "Your account may already have been created. Sign in to continue."

@MainActor
func form(_ server: Server, _ authType: AuthType = .password) -> CreateNetworkView.ViewModel {
    let model = CreateNetworkView.ViewModel(api: SdkApi(), urApiService: server, authType: authType)
    model.networkName = "dana-lab"
    model.password = "correct horse battery"
    model.termsAgreed = true
    return model
}

/// Continue, as the page has it: what it says, or the account it signs in to.
@MainActor
func press(_ model: CreateNetworkView.ViewModel, userAuth: String? = "dana@example.com", jwt: String? = nil, wallet: SdkWalletAuthArgs? = nil) async -> String {
    let result = await model.createNetwork(userAuth: userAuth, authJwt: jwt, authType: jwt == nil ? nil : "google", walletAuth: wallet)
    switch result {
    case .successWithJwt(let jwt): return jwt
    case .successWithVerificationRequired: return "verify"
    case .failure(let error): return createNetworkFailureMessage(error)
    }
}

@MainActor
func createNetwork() async {
    // the same request again, though the referral field reads another code by then
    var server = Server()
    server.ends = ["lost", "answer"]
    var model = form(server)
    model.referralEntry.code = "FRIEND"
    var said = await press(model)
    check(said.hasPrefix(unconfirmed), "a lost answer says \"\(said)\"")
    model.referralEntry.code = ""
    said = await press(model)
    check(said == "account 1", "Continue again says \"\(said)\", not the account that the first request made; it sent \(server.bodies)")
    said = await press(model)
    check(said == "account 1" && server.bodies.count == 2, "Continue after the account was made says \"\(said)\"")

    // past the sdk's time a refusal is about the account that the first request made
    for (found, wanted) in [("password", mayExist), ("login", "account 1"), ("fails", mayExist)] {
        server = Server()
        server.windowMillis = 100
        server.signsIn = found
        server.ends = ["lost"]
        model = form(server)
        _ = await press(model)
        await pause(200)
        await until { model.formIsValid }
        check(model.formIsValid, "Continue is off once the sdk no longer waits")
        said = await press(model)
        check(said == wanted, "a refusal after a lost answer says \"\(said)\", not \"\(wanted)\" (the sign-in: \(found))")
    }

    // no account: the refusal is this sign-up's own
    server = Server()
    server.windowMillis = 100
    server.signsIn = "none"
    server.ends = ["lost"]
    model = form(server)
    _ = await press(model)
    await pause(200)
    said = await press(model)
    check(said == "Network name not available", "a refusal without an account says \"\(said)\"")

    // a wallet signed this request once: only its next sign-in can tell
    server = Server()
    server.windowMillis = 100
    server.ends = ["lost"]
    model = form(server, .solana)
    let wallet = SdkWalletAuthArgs()
    wallet.signature = "signed"
    _ = await press(model, userAuth: nil, wallet: wallet)
    await pause(200)
    said = await press(model, userAuth: nil, wallet: wallet)
    check(said == "Your account may already have been created. Sign in with your wallet again to continue.", "a wallet's refusal after a lost answer says \"\(said)\"")
    check(server.signIns == 0, "a wallet's spent signature was sent again to sign in")

    // a refusal without a lost answer before it is what it says
    server = Server()
    server.ends = ["refused"]
    model = form(server)
    said = await press(model)
    check(said == "Network name not available" && server.signIns == 0, "a first refusal says \"\(said)\"")

    // a busy server ran nothing: Continue waits
    server = Server()
    server.ends = ["busy"]
    model = form(server)
    said = await press(model)
    check(said == "The service is busy right now. Try again in a moment.", "a busy server says \"\(said)\"")
    _ = await press(model)
    check(server.bodies.count == 1, "Continue asked a busy server again at once")
}

@MainActor
func createInstantAccount() async {
    let server = Server()
    server.ends = ["lost", "answer"]
    let model = CreateNetworkInstantView.ViewModel(urApiService: server)
    model.termsAgreed = true
    model.referralEntry.code = "FRIEND"
    _ = await model.createInstantAccount()
    check(model.errorMessage?.hasPrefix(unconfirmed) == true, "a lost answer says \"\(model.errorMessage ?? "")\"")
    // other details would make a second account, and lose the first one's phrase
    model.referralEntry.code = ""
    model.productUpdates = false
    let made = await model.createInstantAccount()
    check(made?.seedphrase == "phrase of account 1", "Create Account again shows \(made?.seedphrase ?? "\"\(model.errorMessage ?? "")\""), not the first account's phrase; it sent \(server.bodies)")
}

#if WAITING
/// The page is opened again while the sign-up still waits.
@MainActor
func openAgain() async {
    var server = Server()
    server.ends = ["lost", "answer"]
    let first = form(server)
    first.referralEntry.code = "FRIEND"
    first.productUpdates = false
    _ = await press(first)
    checkedNames = []
    var model = CreateNetworkView.ViewModel(api: SdkApi(), urApiService: server, authType: .password, userAuth: "Dana@example.com ")
    check(model.createNetworkErrorMessage == "Your account may already be created. To finish, enter the same password and continue.", "the page says \"\(model.createNetworkErrorMessage ?? "")\"")
    check(model.networkName == "dana-lab" && model.termsAgreed && !model.productUpdates, "the form isn't the waiting sign-up's")
    check(model.detailsHeld && !model.passwordHeld && !model.formIsValid, "the form isn't held, or doesn't ask for the password")
    check(!checkedNames.contains("dana-lab"), "the waiting sign-up's own name was checked, and would read as taken")
    model.referralEntry.code = ""
    model.password = "correct horse battery"
    var said = await press(model)
    check(said == "account 1" && !model.detailsHeld, "the same password says \"\(said)\"; sent \(server.bodies)")

    // another password is another request, and its refusal is about the same account
    server = Server()
    server.ends = ["lost"]
    _ = await press(form(server))
    model = CreateNetworkView.ViewModel(api: SdkApi(), urApiService: server, authType: .password, userAuth: "dana@example.com")
    model.password = "another long password"
    said = await press(model)
    check(said == mayExist, "another password says \"\(said)\"")

    // somebody else's sign-up is not offered
    model = CreateNetworkView.ViewModel(api: SdkApi(), urApiService: server, authType: .password, userAuth: "gil@example.com")
    check(model.networkName.isEmpty && !model.detailsHeld, "another person's sign-up was offered")

    let instant = Server()
    instant.ends = ["lost", "answer"]
    let before = CreateNetworkInstantView.ViewModel(urApiService: instant)
    before.termsAgreed = true
    before.referralEntry.code = "FRIEND"
    before.productUpdates = false
    _ = await before.createInstantAccount()
    let after = CreateNetworkInstantView.ViewModel(urApiService: instant)
    check(after.detailsHeld && after.formIsValid && !after.productUpdates && after.referralEntry.code == "FRIEND", "the instant form isn't the waiting sign-up's")
    check(after.errorMessage == "Your account may already be created. To finish, try again without changing anything: its recovery phrase will be shown.", "the instant page says \"\(after.errorMessage ?? "")\"")
    let made = await after.createInstantAccount()
    check(made?.seedphrase == "phrase of account 1", "Create Account shows \(made?.seedphrase ?? "nothing")")
}
#endif

@main
struct SignUp {
    @MainActor
    static func main() async {
        #if WAITING
        await openAgain()
        #else
        await createNetwork()
        await createInstantAccount()
        #endif
        finish()
    }
}
