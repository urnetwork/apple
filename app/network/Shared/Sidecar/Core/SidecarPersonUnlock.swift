//
//  SidecarPersonUnlock.swift
//  URnetwork
//
//  The prompts with which this Mac's person approves what an agent on it asks
//  for (the sdk's SidecarPersonUnlock): the Mac's own unlock, with Touch ID or
//  the account's password, and for what lasts the approval key in its Secure
//  Enclave. The sdk's core decides which one it takes and what it says, only
//  ever after the person pressed Approve. An agent's program can't reach this:
//  nothing outside the app's own page leads here, and the answer is the
//  system's.
//

#if os(macOS)

import Foundation
import LocalAuthentication
import URnetworkSdk

/// The system's check of the person, so a test can stand another in for it.
/// `reply` is called once, also after the context's end.
typealias PersonCheck = (
    _ context: LAContext, _ words: String, _ reply: @escaping (_ isUnlocked: Bool, _ error: Error?) -> Void
) -> Void

final class SidecarPersonUnlock: NSObject, SdkSidecarPersonUnlockProtocol {
    private let check: PersonCheck
    private let chip: SidecarPresenceChip?
    /// the key's own prompt keeps its thread waiting
    private let queue = DispatchQueue(label: "network.ur.sidecar.key", qos: .userInitiated)

    init(check: @escaping PersonCheck = SidecarPersonUnlock.askSystem, chip: SidecarPresenceChip?) {
        self.check = check
        self.chip = chip
    }

    private static func askSystem(
        _ context: LAContext, _ words: String, _ reply: @escaping (_ isUnlocked: Bool, _ error: Error?) -> Void
    ) {
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: words) { isUnlocked, error in
            reply(isUnlocked, error)
        }
    }

    /// A context of one prompt's own: no earlier yes counts for it.
    private static func ownContext() -> LAContext {
        let context = LAContext()
        context.touchIDAuthenticationAllowableReuseDuration = 0
        return context
    }

    // MARK: SdkSidecarPersonUnlockProtocol

    func ask(_ words: String?, answer: SdkSidecarPersonUnlockAnswer?) -> SdkSidecarPersonUnlockPromptProtocol? {
        // a prompt that says nothing is none that a person should answer
        guard let words, !words.isEmpty, let answer else { return nil }
        let context = Self.ownContext()
        check(context, words) { isUnlocked, error in
            if isUnlocked {
                answer.unlocked()
            } else {
                answer.notUnlocked(Self.code(of: error))
            }
        }
        return StandingPrompt(context)
    }

    func askKey(
        _ name: String?, message: Data?, words: String?, answer: SdkSidecarPersonUnlockAnswer?
    ) -> SdkSidecarPersonUnlockPromptProtocol? {
        guard let chip, let name, !name.isEmpty, let message, !message.isEmpty,
              let words, !words.isEmpty, let answer else { return nil }
        let context = Self.ownContext()
        queue.async {
            do {
                // gobind writes `signed`, a word of C, with a line after it
                answer.signed_(try chip.sign(name, message, reason: words, in: context))
            } catch {
                answer.notSigned(SidecarPresenceKeys.statusId(error))
            }
        }
        return StandingPrompt(context)
    }

    /// The LAError's own number, by which the core names the reason. Another
    /// error has none, and reads as a prompt that failed.
    static func code(of error: Error?) -> Int64 {
        guard let error = error as NSError?, error.domain == LAError.errorDomain else { return 0 }
        return Int64(error.code)
    }
}

/// The prompt on the screen, for the sdk to take away.
private final class StandingPrompt: NSObject, SdkSidecarPersonUnlockPromptProtocol {
    private let context: LAContext

    init(_ context: LAContext) {
        self.context = context
    }

    func cancel() {
        context.invalidate()
    }
}

#endif
