// The stored sign-in readers (StoredSignInRead.swift) against the synthetic
// sdk: what the startup finds in each stored state, and the jwt the manager
// shows. The startup decided this on the main actor before its read moved to
// the device work queue; it must decide the same now. One scenario per
// process, named by the argument.

import Foundation
import URnetworkSdk

var checks = 0
var failures: [String] = []

func check(_ passed: Bool, _ what: String) {
    checks += 1
    if !passed {
        failures.append(what)
    }
}

func localState(byJwt: String = "", byClientJwt: String = "", instanceId: String = "", unavailable: Bool = false) -> SdkLocalState {
    let localState = SdkLocalState()
    localState.byJwt = byJwt
    localState.byClientJwt = byClientJwt
    localState.instanceId = instanceId
    localState.unavailable = unavailable
    return localState
}

let admin = "synthetic-jwt:synthetic-network:pro"
let client = "synthetic-client-jwt"
let instance = "synthetic-instance"

@main
enum StoredSignInReads {
    static func main() {
        let scenario = CommandLine.arguments.dropFirst().first ?? ""
        switch scenario {
        case "startup":
            // nothing stored: the sign-in screen
            check(StoredAuthenticationRead.read(localState()) == .empty,
                  "an empty store did not read as empty")
            // a saved session: its client credential, which the device comes up with
            check(StoredAuthenticationRead.read(localState(byJwt: admin, byClientJwt: client, instanceId: instance)) == .client(client),
                  "a saved session did not read its client credential")
            // a client credential without its instance is still the device's
            check(StoredAuthenticationRead.read(localState(byJwt: admin, byClientJwt: client)) == .client(client),
                  "a client credential without an instance did not read as the client")
            // a store that cannot be read keeps the session: never the sign-in screen
            check(StoredAuthenticationRead.read(localState(byJwt: admin, byClientJwt: client, instanceId: instance, unavailable: true)) == .unavailable,
                  "an unreadable store did not read as unavailable")
            check(StoredAuthenticationRead.read(localState(unavailable: true)) == .unavailable,
                  "an unreadable empty store read as something other than unavailable: it would show the sign-in screen")
            // a sign-in without its client credential is kept and retried, never
            // read as empty
            check(StoredAuthenticationRead.read(localState(byJwt: admin)) == .incomplete,
                  "an admin credential without its client did not read as incomplete")
            check(StoredAuthenticationRead.read(localState(instanceId: instance)) == .incomplete,
                  "an instance alone did not read as incomplete")
            check(StoredAuthenticationRead.read(localState(byJwt: admin, instanceId: instance)) == .incomplete,
                  "an admin credential and an instance without the client did not read as incomplete")
        case "jwt":
            // a stored jwt that parses is shown, with its claims
            let stored = StoredJwtRead.read(localState(byJwt: admin, byClientJwt: client))
            check(stored.storedByJwt == admin, "the stored jwt was not read as stored")
            check(stored.parsedJwt?.networkName == "synthetic-network" && stored.parsedJwt?.pro == true,
                  "the stored jwt's claims were not read")
            // one that does not parse is shown as none, and kept as stored
            let malformed = StoredJwtRead.read(localState(byJwt: "synthetic-malformed"))
            check(malformed.parsedJwt == nil, "a jwt that does not parse was shown")
            check(malformed.storedByJwt == "synthetic-malformed", "a jwt that does not parse was not kept as stored")
            // none stored, and an unreadable store: no jwt
            let none = StoredJwtRead.read(localState())
            check(none.parsedJwt == nil && none.storedByJwt.isEmpty, "an empty store showed a jwt")
            let unreadable = StoredJwtRead.read(localState(byJwt: admin, unavailable: true))
            check(unreadable.parsedJwt == nil && unreadable.storedByJwt.isEmpty, "an unreadable store showed a jwt")
        default:
            FileHandle.standardError.write("unknown scenario \(scenario)\n".data(using: .utf8)!)
            exit(2)
        }

        if failures.isEmpty {
            print("stored sign-in reads, \(scenario): \(checks) checks passed")
        } else {
            for failure in failures {
                print("stored sign-in reads, \(scenario): \(failure)")
            }
            exit(1)
        }
    }
}
