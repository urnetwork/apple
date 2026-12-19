import Foundation
import URnetworkSdk

extension EarlyAccessState {
    /// A missing program removes the card, including any old membership links.
    static func read(_ snapshot: SdkEarlyAccessSnapshot?) -> EarlyAccessState? {
        guard let snapshot, snapshot.offered, snapshot.program == EarlyAccessProgram.sidecar else {
            return nil
        }
        if snapshot.guest {
            return EarlyAccessState(membership: .notRequested, guest: true)
        }

        let daily = Int(exactly: snapshot.dailyAdmit)
        let millis = snapshot.requestTimeUnixMillis()
        let asked = millis > 0 ? Date(timeIntervalSince1970: Double(millis) / 1000) : nil
        if snapshot.isAdmitted() {
            return EarlyAccessState(
                membership: .admitted,
                requestTime: asked,
                links: EarlyAccessLinks(
                    testflight: link(snapshot.testflightUrl),
                    play: link(snapshot.playUrl)
                ),
                dailyAdmit: daily
            )
        }
        if snapshot.isWaitlisted() {
            let place = snapshot.hasPlace()
            return EarlyAccessState(
                membership: .waitlisted,
                requestTime: asked,
                position: place ? Int(exactly: snapshot.position) : nil,
                waiting: place ? Int(exactly: snapshot.waiting) : nil,
                paused: snapshot.paused,
                pauseReason: snapshot.paused ? .parse(snapshot.pauseReason) : nil,
                dailyAdmit: daily
            )
        }
        return EarlyAccessState(membership: .notRequested, dailyAdmit: daily)
    }

    private static func link(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

@MainActor
final class SdkEarlyAccessCalls: EarlyAccessCalling {
    private let api: SdkApi

    init(api: SdkApi) {
        self.api = api
    }

    func request(program: String) async -> EarlyAccessCallResult {
        await submit(program: program, leave: false)
    }

    func leave(program: String) async -> EarlyAccessCallResult {
        await submit(program: program, leave: true)
    }

    /// Capture the SDK's current network credential on the same actor as the
    /// tap. The SDK holds the sign-in and the operation key across retries.
    private func submit(program: String, leave: Bool) async -> EarlyAccessCallResult {
        guard program == EarlyAccessProgram.sidecar else { return .failed }
        return await withCheckedContinuation { continuation in
            let args = SdkEarlyAccessArgs()
            args.program = program
            let callback = EarlyAccessAnswer { result, error in
                continuation.resume(returning: Self.answer(result, error: error))
            }
            if leave {
                api.earlyAccessLeave(args, callback: callback)
            } else {
                api.earlyAccessRequest(args, callback: callback)
            }
        }
    }

    nonisolated static func answer(_ result: SdkEarlyAccessResult?, error: Error?) -> EarlyAccessCallResult {
        guard error == nil, let result else { return .failed }
        if result.isGuestRefusal() { return .guest }
        return result.error == nil ? .done : .failed
    }
}

private final class EarlyAccessAnswer: OneShotSdkCallback<SdkEarlyAccessResult, SdkEarlyAccessCallbackProtocol>, SdkEarlyAccessCallbackProtocol {
    func result(_ result: SdkEarlyAccessResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

extension BetaEvents.Event {
    /// Keep all properties on the SDK's closed list.
    func sdkEvent() -> SdkClientEvent? {
        let program = EarlyAccessProgram.sidecar
        switch name {
        case "early_access.card_shown":
            return SdkNewEarlyAccessCardShownEvent(program, BetaEvents.surface)
        case "early_access.requested":
            return SdkNewEarlyAccessRequestedEvent(program, BetaEvents.surface)
        case "early_access.left":
            guard let from = props["from"] else { return nil }
            return SdkNewEarlyAccessLeftEvent(program, from)
        case "early_access.link_tapped":
            guard let platform = props["platform"] else { return nil }
            return SdkNewEarlyAccessLinkTappedEvent(program, platform)
        default:
            return nil
        }
    }
}
