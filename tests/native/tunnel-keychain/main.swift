// The tunnel's keychain queue, its stores and the vpn manager's rpc session
// keeper (TunnelKeychain.swift) against an in-memory keychain (Keychain.swift):
// every keychain call the main actor hands over runs off the main thread, the
// main actor goes on while securityd holds a call, answers land on the main
// actor in the order the calls were queued, and the rpc session and the
// restart credential keep the results they had when the main actor made the
// calls itself. One scenario per process, named by the argument.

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

let keychain = FakeKeychain.shared
let instance = "synthetic-instance"

/// A jwt the shared store reads the times of, as the sdk's are: the payload's
/// iat and exp. Synthetic values only.
func syntheticJwt(issuedAt: Int64) -> String {
    // a fixed key order, so the same times always make the same token
    let payload = Data("{\"iat\":\(issuedAt),\"exp\":\(issuedAt + 1_000_000)}".utf8)
    let encoded = payload.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    return "e30.\(encoded).synthetic-signature"
}

/// Once every keychain call queued before has run and its answer landed.
@MainActor
func drained() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        TunnelKeychain.perform({ () }) { _ in
            continuation.resume()
        }
    }
}

@MainActor
func prepared(_ keeper: RpcSessionKeeper) async -> RpcSession? {
    await withCheckedContinuation { continuation in
        keeper.prepare(isCurrent: { true }) { session in
            continuation.resume(returning: session)
        }
    }
}

/// The rpc session and the restart credential as the device's bring-up reads
/// them: off the main actor, waiting its turn on the keychain queue.
@MainActor
func storedCredentials() async -> (rpcSession: RpcSessionStoreLoadResult, byJwt: String?) {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let read = TunnelKeychain.performAndWait {
                (rpcSession: RpcSessionStore.loadResult(), byJwt: SharedTunnelJwtStore.load(expectedInstanceId: instance))
            }
            continuation.resume(returning: read)
        }
    }
}

/// Every call made from the main actor runs off the main thread, the main
/// actor goes on while securityd holds the calls, and their answers land on
/// the main actor.
@MainActor
func mainActorScenario() async {
    let keeper = RpcSessionKeeper()
    // securityd answers in a later turn of the main queue, once it holds a
    // call: a call held on the main thread holds that turn back, until the
    // gate's bound, which the keychain records
    keychain.closeGate {
        DispatchQueue.main.async {
            keychain.openGate()
        }
    }

    // a start's rpc session, read and made while securityd holds every call
    var landedSession: RpcSession?? = .none
    var landedOnMain = true
    keeper.prepare(isCurrent: { true }) { session in
        landedOnMain = landedOnMain && Thread.isMainThread
        landedSession = .some(session)
    }
    // a jwt refresh's write, the profile refresh's read, and a sign-out's clear
    var saved: Bool?
    TunnelKeychain.perform({
        SharedTunnelJwtStore.save(byJwt: syntheticJwt(issuedAt: 2_000_000_000), instanceId: instance)
    }) { answer in
        landedOnMain = landedOnMain && Thread.isMainThread
        saved = answer
    }
    var read: String??
    TunnelKeychain.perform({
        SharedTunnelJwtStore.load(expectedInstanceId: instance)
    }) { answer in
        landedOnMain = landedOnMain && Thread.isMainThread
        read = .some(answer)
    }
    TunnelKeychain.enqueue { SharedTunnelJwtStore.clear() }

    // the main actor is here while securityd holds them: nothing has landed
    check(landedSession == nil && saved == nil && read == nil,
          "an answer landed before securityd answered: the call ran on the main actor")
    await drained()

    var counts = keychain.counts
    check(0 < counts.heldCalls, "securityd held no call: the scenario did not run")
    check(counts.gateTimeouts == 0, "a keychain call waited on the main thread for securityd (\(counts.gateTimeouts) held to the bound)")
    check(counts.mainThreadCalls == 0, "\(counts.mainThreadCalls) keychain calls ran on the main thread")
    check(landedOnMain, "an answer landed off the main thread")
    check(landedSession != nil && keeper.session != nil && keeper.state == .pending,
          "the start's fresh session did not land, saved pending")
    check(saved == true && read == .some(syntheticJwt(issuedAt: 2_000_000_000)),
          "the restart credential's write and read did not land in order")

    // the rpc connection's confirmed write and a pending session given up,
    // made from the main actor too
    if let session = keeper.session {
        keeper.confirm(session)
        check(keeper.state == .pending, "the session was confirmed before its write landed")
        await drained()
        check(keeper.state == .confirmed, "the confirmed write did not land")
    }
    let pending = RpcSessionKeeper()
    TunnelKeychain.enqueue { RpcSessionStore.clear() }
    if let session = await prepared(pending) {
        pending.discardPending(session)
    }
    await drained()
    counts = keychain.counts
    check(counts.mainThreadCalls == 0, "\(counts.mainThreadCalls) keychain calls ran on the main thread")
}

/// The keeper keeps the results the vpn manager had when it made the calls on
/// the main actor: fresh material saved pending, confirmed on connection,
/// only a pending session given up, a saved session reused, and nothing on
/// its way from the keychain replacing what the main actor holds now.
@MainActor
func rpcSessionScenario() async {
    let keeper = RpcSessionKeeper()
    let first = await prepared(keeper)
    check(first != nil && keeper.session == first && keeper.state == .pending,
          "no session saved: fresh material is not saved pending")
    check(SdkSyntheticGeneratedKeyMaterialCount() == 1, "fresh material was not made once")
    var stored = await storedCredentials()
    check(stored.rpcSession == first.map { .pending($0) }, "the fresh session was not saved pending")

    // the current session answers at once, with no keychain call
    let callsBefore = keychain.counts.calls
    var current: RpcSession?
    keeper.prepare(isCurrent: { true }) { current = $0 }
    check(current == first && keychain.counts.calls == callsBefore, "a current session was read again")

    // the connection confirms it, once its write lands
    guard let first else {
        return
    }
    keeper.confirm(first)
    await drained()
    stored = await storedCredentials()
    check(keeper.state == .confirmed && stored.rpcSession == .confirmed(first), "the connection did not confirm the session")
    let callsConfirmed = keychain.counts.calls
    keeper.confirm(first)
    await drained()
    check(keychain.counts.calls == callsConfirmed, "a confirmed session was written again")

    // only a pending session is given up: a confirmed one stays saved, and the
    // next start reads it
    keeper.discardPending(first)
    check(keeper.session == nil && keeper.state == nil, "a session given up is still current")
    await drained()
    stored = await storedCredentials()
    check(stored.rpcSession == .confirmed(first), "giving up removed a confirmed session")
    let reread = await prepared(keeper)
    check(reread == first && keeper.state == .confirmed && SdkSyntheticGeneratedKeyMaterialCount() == 1,
          "the next start did not reuse the confirmed session")

    // a start superseded while its read was on its way keeps nothing and hears
    // nothing; the next start reads what it saved
    TunnelKeychain.enqueue { RpcSessionStore.clear() }
    let superseded = RpcSessionKeeper()
    var supersededAnswered = false
    superseded.prepare(isCurrent: { false }) { _ in supersededAnswered = true }
    await drained()
    check(!supersededAnswered && superseded.session == nil, "a superseded start's session landed")
    let generated = SdkSyntheticGeneratedKeyMaterialCount()
    let next = await prepared(superseded)
    stored = await storedCredentials()
    check(next != nil && next != first && stored.rpcSession == next.map { .pending($0) } &&
          SdkSyntheticGeneratedKeyMaterialCount() == generated,
          "the next start did not read the pending session the superseded one saved")

    // a pending session given up leaves the keychain, and the next start
    // makes another
    if let next {
        superseded.discardPending(next)
        await drained()
        stored = await storedCredentials()
        check(stored.rpcSession == .missing, "a pending session given up was not removed")
        let fresh = await prepared(superseded)
        check(fresh != nil && fresh != next && SdkSyntheticGeneratedKeyMaterialCount() == generated + 1,
              "the start after a pending session was given up did not make fresh material")

        // a confirmation that lands after its session was given up changes
        // nothing here, and the keychain keeps the confirmed write made first
        if let fresh {
            superseded.confirm(fresh)
            superseded.discardPending(fresh)
            await drained()
            stored = await storedCredentials()
            check(superseded.session == nil && superseded.state == nil, "a confirmation landed for a session given up")
            check(stored.rpcSession == .confirmed(fresh), "the confirmed write queued first did not stay")
        }
    }

    // a failed confirmed write leaves the session pending and says so, only
    // while it is still the current one
    TunnelKeychain.enqueue { RpcSessionStore.clear() }
    let failing = RpcSessionKeeper()
    if let session = await prepared(failing) {
        keychain.setFailures(reads: false, writes: true)
        var unconfirmed = 0
        failing.confirm(session) { unconfirmed += 1 }
        await drained()
        check(failing.state == .pending && unconfirmed == 1, "a failed confirmed write did not leave the session pending")
        failing.confirm(session) { unconfirmed += 1 }
        failing.discardPending(session)
        await drained()
        check(unconfirmed == 1, "a failed write for a session given up ran its handler")
        keychain.setFailures(reads: false, writes: false)
    }

    // a corrupt saved session is replaced with fresh material, and storage
    // that cannot be read makes none
    keychain.put(service: "network.ur.rpc-session", account: "device-rpc-session", data: Data("synthetic-corrupt".utf8))
    let corrupt = RpcSessionKeeper()
    let replaced = await prepared(corrupt)
    stored = await storedCredentials()
    check(replaced != nil && stored.rpcSession == replaced.map { .pending($0) }, "a corrupt session was not replaced")
    keychain.setFailures(reads: true, writes: false)
    let unavailable = RpcSessionKeeper()
    let generatedBefore = SdkSyntheticGeneratedKeyMaterialCount()
    let none = await prepared(unavailable)
    check(none == nil && unavailable.session == nil && SdkSyntheticGeneratedKeyMaterialCount() == generatedBefore,
          "unreadable storage made fresh material")
    keychain.setFailures(reads: false, writes: false)
}

/// One queue runs the calls in the order they were made: a sign-out's clears
/// before the next sign-in's reads, wherever those run, and a seed made after
/// a clear stays.
@MainActor
func orderScenario() async {
    let keeper = RpcSessionKeeper()
    guard let session = await prepared(keeper) else {
        check(false, "no session was made")
        return
    }
    keeper.confirm(session)
    TunnelKeychain.perform({
        SharedTunnelJwtStore.save(byJwt: syntheticJwt(issuedAt: 2_000_000_000), instanceId: instance)
    }) { _ in }
    await drained()

    // a sign-out's clears, held by securityd, then the next bring-up's reads,
    // off the main actor
    keychain.closeGate {
        DispatchQueue.main.async {
            keychain.openGate()
        }
    }
    TunnelKeychain.enqueue { RpcSessionStore.clear() }
    TunnelKeychain.enqueue { SharedTunnelJwtStore.clear() }
    let read = await storedCredentials()
    check(read.rpcSession == .missing && read.byJwt == nil, "the bring-up read the signed-out account's credentials")

    // the next sign-in's seed after a clear stays, and the freshest of two
    // writes is read
    TunnelKeychain.enqueue { SharedTunnelJwtStore.clear() }
    var seeded: String??
    TunnelKeychain.perform({
        SharedTunnelJwtStore.seedIfMissing(byJwt: syntheticJwt(issuedAt: 2_000_000_100), instanceId: instance)
    }) { seeded = .some($0) }
    TunnelKeychain.perform({
        SharedTunnelJwtStore.save(byJwt: syntheticJwt(issuedAt: 2_000_000_050), instanceId: instance)
    }) { _ in }
    var freshest: String??
    TunnelKeychain.perform({
        SharedTunnelJwtStore.load(expectedInstanceId: instance)
    }) { freshest = .some($0) }
    await drained()
    check(seeded == .some(syntheticJwt(issuedAt: 2_000_000_100)), "the seed after a sign-out's clear did not stay")
    check(freshest == .some(syntheticJwt(issuedAt: 2_000_000_100)), "an older write replaced the freshest credential")

    // answers land in the order their calls were queued
    var landings: [Int] = []
    for index in 0..<8 {
        TunnelKeychain.perform({ index }) { landings.append($0) }
    }
    await drained()
    check(landings == Array(0..<8), "answers landed out of order: \(landings)")
    check(keychain.counts.mainThreadCalls == 0, "a keychain call ran on the main thread")
}

// The in-memory keychain must stand in for the Security framework's before
// anything is written: a read of the rpc session, off the main thread,
// reaches it, or the driver stops.
let probed = DispatchSemaphore(value: 0)
DispatchQueue.global(qos: .userInitiated).async {
    _ = TunnelKeychain.performAndWait { RpcSessionStore.loadResult() }
    probed.signal()
}
probed.wait()
guard keychain.counts.calls == 1 else {
    print("tunnel keychain: the in-memory keychain does not stand in for the Security framework's; stopped before any write")
    exit(3)
}

let scenario = CommandLine.arguments.dropFirst().first ?? ""
Task { @MainActor in
    switch scenario {
    case "main-actor":
        await mainActorScenario()
    case "rpc-session":
        await rpcSessionScenario()
    case "order":
        await orderScenario()
    default:
        FileHandle.standardError.write("unknown scenario \(scenario)\n".data(using: .utf8)!)
        exit(2)
    }
    if failures.isEmpty {
        print("tunnel keychain, \(scenario): \(checks) checks passed")
        exit(0)
    }
    for failure in failures {
        print("tunnel keychain, \(scenario): \(failure)")
    }
    exit(1)
}
// the main run loop serves the main queue on the main thread (dispatchMain
// would serve it from another thread, which is not the main thread)
RunLoop.main.run()
