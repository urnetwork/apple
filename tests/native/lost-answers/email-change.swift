import Foundation
import URnetworkSdk

// The production model of the Change email sheet, over a server whose answers
// come after the sheet closed.

@MainActor
final class Server: UrApiServiceProtocol {
    let gate = Gate()
    var sent: SdkAuthEmailChangeRecheck?
    var confirmed: SdkAuthEmailChangeConfirmRecheck?
    private(set) var cancels = 0
    private(set) var cancelsInFlight = 0
    private var running = false

    private func run() async {
        running = true
        await gate.answer()
        running = false
    }

    func authEmailChange(newEmail: String) async -> SdkAuthEmailChangeRecheck? {
        await run()
        return sent
    }

    func authEmailChangeConfirm(currentCode: String, newCode: String, newEmail: String) async -> SdkAuthEmailChangeConfirmRecheck? {
        await run()
        return confirmed
    }

    func authEmailChangeCancel() async -> (result: SdkAuthEmailChangeCancelResult?, err: Error?) {
        cancels += 1
        cancelsInFlight += running ? 1 : 0
        return (nil, nil)
    }
}

func sent(_ outcome: String) -> SdkAuthEmailChangeRecheck {
    let sent = SdkAuthEmailChangeRecheck()
    sent.outcome = outcome
    if outcome == SdkRecheckOutcomeDone {
        sent.result = SdkAuthEmailChangeResult()
        sent.result!.currentEmail = "d***@example.com"
        sent.result!.newEmail = "new@example.com"
    }
    return sent
}

func confirmed(_ outcome: String, complete: Bool, error: String = "") -> SdkAuthEmailChangeConfirmRecheck {
    let confirmed = SdkAuthEmailChangeConfirmRecheck()
    confirmed.outcome = outcome
    guard outcome != SdkRecheckOutcomeUnknown else { return confirmed }
    let result = SdkAuthEmailChangeConfirmResult()
    result.complete = complete
    result.email = "new@example.com"
    if !error.isEmpty {
        result.error = SdkAuthEmailChangeError()
        result.error!.code = error
    }
    confirmed.result = result
    return confirmed
}

/// Presses Send codes, and closes the sheet while the request runs: the
/// cancels, of which `wanted` are waited for.
@MainActor
func closeWhileSending(_ answer: SdkAuthEmailChangeRecheck, wanted: Int) async -> Int {
    let server = Server()
    server.sent = answer
    let model = EmailChangeModel(api: server)
    model.newEmail = "new@example.com"
    let work = Task { await model.sendCodes() }
    await until { server.gate.asked == 1 }
    // Cancel, and then the sheet disappears
    model.cancelIfWaiting()
    model.cancelIfWaiting()
    server.gate.open()
    await work.value
    await until { server.cancels == wanted }
    await pause(50)
    return server.cancels
}

/// Presses Change email, and closes the sheet while the request runs: whether
/// the email is changed for the app, and the cancels.
@MainActor
func closeWhileConfirming(_ answer: SdkAuthEmailChangeConfirmRecheck, wanted: Int) async -> (Bool, Int, Int) {
    let server = Server()
    server.sent = sent(SdkRecheckOutcomeDone)
    server.confirmed = answer
    let model = EmailChangeModel(api: server)
    model.newEmail = "new@example.com"
    let codes = Task { await model.sendCodes() }
    await until { server.gate.asked == 1 }
    server.gate.open()
    await codes.value
    model.currentCode = "111111"
    model.newCode = "222222"
    let work = Task { await model.confirm() }
    await until { server.gate.asked == 2 }
    model.cancelIfWaiting()
    model.cancelIfWaiting()
    server.gate.open()
    let isChanged = await work.value
    await until { server.cancels == wanted }
    await pause(50)
    return (isChanged, server.cancels, server.cancelsInFlight)
}

@main
struct EmailChange {
    @MainActor
    static func main() async {
        var cancels = await closeWhileSending(sent(SdkRecheckOutcomeDone), wanted: 1)
        check(cancels == 1, "the codes came after the sheet closed, and the change was cancelled \(cancels) times: it waits")
        cancels = await closeWhileSending(sent(SdkRecheckOutcomeUnknown), wanted: 1)
        check(cancels == 1, "the codes may be sent after the sheet closed, and the change was cancelled \(cancels) times: it may wait")
        cancels = await closeWhileSending(sent(SdkRecheckOutcomeNotDone), wanted: 0)
        check(cancels == 0, "nothing was sent, and a change was cancelled \(cancels) times")

        var (isChanged, ended, inFlight) = await closeWhileConfirming(confirmed(SdkRecheckOutcomeDone, complete: true), wanted: 0)
        check(isChanged, "the email changed after the sheet closed, and the app isn't told: it shows the old one")
        check(ended == 0, "a change that was made was cancelled \(ended) times, \(inFlight) of them while its confirmation ran")
        (isChanged, ended, inFlight) = await closeWhileConfirming(confirmed(SdkRecheckOutcomeNotDone, complete: false, error: SdkAuthEmailChangeErrorCodeCodeInvalid), wanted: 1)
        check(!isChanged && ended == 1 && inFlight == 0, "a wrong code after the sheet closed: cancelled \(ended) times, \(inFlight) of them while its confirmation ran")
        (isChanged, ended, inFlight) = await closeWhileConfirming(confirmed(SdkRecheckOutcomeUnknown, complete: false), wanted: 0)
        check(!isChanged && ended == 0, "a confirmation that may still run was cancelled \(ended) times")
        finish()
    }
}
