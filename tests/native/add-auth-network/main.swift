// Runs the add sheet's guarded AddAuth (AddAuthRequest.swift) with the network
// that asked signed in, and with another or none. The api here records the
// network each request is for.
// Prints one line of answers, read by test-add-auth-network_test.go.
// Synthetic values only.

import Foundation
import URnetworkSdk

/// The part of the app's protocol the guarded AddAuth uses.
protocol UrApiServiceProtocol {
    var signedInNetworkId: String? { get }
    func addAuth(_ args: SdkAddAuthArgs) async throws -> SdkAddAuthResult
}

struct Refused: Error {}

/// The api: one credential, and the network of each request.
final class Api: UrApiServiceProtocol {
    var byJwt = ""
    var refuses = false
    /// the network each request was added to
    private(set) var addedTo: [String] = []

    var signedInNetworkId: String? {
        networkIdOfByJwt(byJwt)
    }

    func addAuth(_ args: SdkAddAuthArgs) async throws -> SdkAddAuthResult {
        if refuses {
            throw Refused()
        }
        addedTo.append(networkIdOfByJwt(byJwt) ?? "")
        return SdkAddAuthResult()
    }
}

let first = "00000000-0000-0000-0000-00000000000a"
let second = "00000000-0000-0000-0000-00000000000b"

/// A network credential with a synthetic signature. `renewal` makes another
/// credential of the same network.
func byJwt(_ networkId: String?, renewal: Int = 0) -> String {
    var claims: [String: Any] = ["user_id": "00000000-0000-0000-0000-0000000000ff", "exp": 1_900_000_000 + renewal]
    if let networkId {
        claims["network_id"] = networkId
    }
    let header = BrowserSso.base64UrlEncode(Data("{\"alg\":\"none\"}".utf8))
    let payload = BrowserSso.base64UrlEncode(try! JSONSerialization.data(withJSONObject: claims))
    return "\(header).\(payload).synthetic"
}

/// An attempt starts under `asked`; when the provider's page answers, the api
/// holds `answered`. What was sent, and to which network.
@MainActor
func attempt(asked: String, answered: String) async -> (sent: Bool, addedTo: [String]) {
    let api = Api()
    api.byJwt = asked
    let askedBy = api.signedInNetworkId
    api.byJwt = answered
    let sent = (try? await api.addAuth(SdkAddAuthArgs(), askedBy: askedBy)) ?? false
    return (sent, api.addedTo)
}

/// The sheet closes while the page is open: its task is cancelled before the
/// page answers. The network stays signed in.
@MainActor
func closed() async -> (sent: Bool, addedTo: [String]) {
    let api = Api()
    api.byJwt = byJwt(first)
    let askedBy = api.signedInNetworkId
    let task = Task { @MainActor in
        (try? await api.addAuth(SdkAddAuthArgs(), askedBy: askedBy)) ?? false
    }
    task.cancel()
    return (await task.value, api.addedTo)
}

/// The server's refusal of a request that was sent is the caller's to word.
@MainActor
func refused() async -> Bool {
    let api = Api()
    api.byJwt = byJwt(first)
    api.refuses = true
    do {
        _ = try await api.addAuth(SdkAddAuthArgs(), askedBy: first)
        return false
    } catch {
        return error is Refused
    }
}

let stayed = await attempt(asked: byJwt(first), answered: byJwt(first))
let renewed = await attempt(asked: byJwt(first), answered: byJwt(first, renewal: 1))
let another = await attempt(asked: byJwt(first), answered: byJwt(second))
let signedOut = await attempt(asked: byJwt(first), answered: "")
let askedByNone = await attempt(asked: "", answered: byJwt(second))
let noneAtAll = await attempt(asked: "", answered: "")
let unnamed = await attempt(asked: byJwt(nil), answered: byJwt(nil))
let empty = await attempt(asked: byJwt(""), answered: byJwt(""))
let closedSheet = await closed()
let refusal = await refused()

let answers: [(String, Bool)] = [
    ("added to the network that asked", stayed.sent && stayed.addedTo == [first]),
    ("added after its credential renewed", renewed.sent && renewed.addedTo == [first]),
    ("not added to another network", !another.sent && another.addedTo.isEmpty),
    ("not sent signed out", !signedOut.sent && signedOut.addedTo.isEmpty),
    ("not added when nobody was signed in to ask", !askedByNone.sent && askedByNone.addedTo.isEmpty),
    ("two missing networks are not the same one", !noneAtAll.sent && noneAtAll.addedTo.isEmpty),
    ("nor two credentials that name none", !unnamed.sent && unnamed.addedTo.isEmpty),
    ("nor two empty names", !empty.sent && empty.addedTo.isEmpty),
    ("not sent after the sheet closed", !closedSheet.sent && closedSheet.addedTo.isEmpty),
    ("a refusal reaches the sheet", refusal),
    ("no credential names no network", networkIdOfByJwt("") == nil && networkIdOfByJwt("not a jwt") == nil),
]
let wrong = answers.filter { !$0.1 }.map(\.0)
print(wrong.isEmpty ? "ok" : "wrong: " + wrong.joined(separator: ", "))
