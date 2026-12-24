//
//  SidecarPersonUnlock.swift
//  URnetwork
//
//  This Mac's own unlock, with Touch ID or the account's password (the sdk's
//  SidecarPersonUnlock): what lets the person approve what an agent on this
//  Mac asks for, on a Mac without an approval key. The sdk's core decides when
//  it asks and with which words, only ever after the person pressed Approve.
//  An agent's program can't reach this: nothing outside the app's own page
//  leads here, and the answer is the system's.
//

#if os(macOS)

import Foundation
import LocalAuthentication
import URnetworkSdk

/// One prompt of the system's, so a test can stand another in for it.
protocol PersonUnlockPrompt: AnyObject {
    /// Shows it. `reply` is called once, also after `end`.
    func ask(_ words: String, _ reply: @escaping (_ isUnlocked: Bool, _ error: Error?) -> Void)
    /// Takes it off the screen.
    func end()
}

private final class SystemUnlockPrompt: PersonUnlockPrompt {
    // each prompt has a context of its own: no earlier yes counts for it
    private let context = LAContext()

    func ask(_ words: String, _ reply: @escaping (_ isUnlocked: Bool, _ error: Error?) -> Void) {
        context.touchIDAuthenticationAllowableReuseDuration = 0
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: words) { isUnlocked, error in
            reply(isUnlocked, error)
        }
    }

    func end() {
        context.invalidate()
    }
}

final class SidecarPersonUnlock: NSObject, SdkSidecarPersonUnlockProtocol {
    private let makePrompt: () -> PersonUnlockPrompt

    init(makePrompt: @escaping () -> PersonUnlockPrompt = SystemUnlockPrompt.init) {
        self.makePrompt = makePrompt
    }

    // MARK: SdkSidecarPersonUnlockProtocol

    func ask(_ words: String?, answer: SdkSidecarPersonUnlockAnswer?) -> SdkSidecarPersonUnlockPromptProtocol? {
        // a prompt that says nothing is none that a person should answer
        guard let words, !words.isEmpty, let answer else { return nil }
        let prompt = makePrompt()
        prompt.ask(words) { isUnlocked, error in
            if isUnlocked {
                answer.unlocked()
            } else {
                answer.notUnlocked(Self.code(of: error))
            }
        }
        return StandingUnlockPrompt(prompt)
    }

    /// The LAError's own number, by which the core names the reason. Another
    /// error has none, and reads as a prompt that failed.
    static func code(of error: Error?) -> Int64 {
        guard let error = error as NSError?, error.domain == LAError.errorDomain else { return 0 }
        return Int64(error.code)
    }
}

/// The prompt on the screen, for the sdk to take away.
private final class StandingUnlockPrompt: NSObject, SdkSidecarPersonUnlockPromptProtocol {
    private let prompt: PersonUnlockPrompt

    init(_ prompt: PersonUnlockPrompt) {
        self.prompt = prompt
    }

    func cancel() {
        prompt.end()
    }
}

#endif
