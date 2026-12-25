//
//  SidecarPersonUnlockTests.swift
//  networkTests
//

#if os(macOS)

import Foundation
import LocalAuthentication
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * The Mac's prompts over checks that stand in for the system's: each shows the
 * core's words as they are, asks once for each call, and has a context of its
 * own. The prompts themselves, with Touch ID and the password, need a real
 * Mac.
 */
struct SidecarPersonUnlockTests {

    private final class Asked {
        var words: [String] = []
        var contexts: [LAContext] = []
    }

    private final class Chip: SidecarPresenceChip {
        var signs: [[String]] = []
        let signed = DispatchSemaphore(value: 0)

        var isThere: Bool { true }
        func personCheckRefusal() -> Error? { nil }
        func create(_ name: String) throws -> Data { Data() }
        func has(_ name: String) throws -> Bool { true }
        func remove(_ name: String) {}

        func sign(_ name: String, _ message: Data, reason: String, in context: LAContext) throws -> Data {
            signs.append([name, String(decoding: message, as: UTF8.self), reason])
            signed.signal()
            return Data("a signature".utf8)
        }
    }

    @Test func asksOnceForEachCallInAContextOfItsOwn() {
        let asked = Asked()
        let unlock = SidecarPersonUnlock(check: { context, words, _ in
            asked.words.append(words)
            asked.contexts.append(context)
        }, chip: nil)
        let words = ["approve: send mail (request 4F7K)", "approve: send mail (request 9Q2M)"]
        for each in words {
            #expect(unlock.ask(each, answer: SdkSidecarPersonUnlockAnswer()) != nil)
        }
        #expect(asked.words == words)
        #expect(asked.contexts.count == 2 && asked.contexts[0] !== asked.contexts[1])
        #expect(asked.contexts.allSatisfy { $0.touchIDAuthenticationAllowableReuseDuration == 0 })
    }

    @Test func asksNothingWithoutWords() {
        let unlock = SidecarPersonUnlock(check: { _, _, _ in Issue.record("a prompt that says nothing") }, chip: Chip())
        #expect(unlock.ask("", answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.ask(nil, answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.ask("approve: send mail", answer: nil) == nil)
        let message = Data("a message".utf8)
        #expect(unlock.askKey("a key", message: message, words: "", answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.askKey("", message: message, words: "approve", answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.askKey("a key", message: Data(), words: "approve", answer: SdkSidecarPersonUnlockAnswer()) == nil)
    }

    /// A Mac without a chip has no key to ask for.
    @Test func theKeySignsTheMessageUnderTheSameWords() {
        let chip = Chip()
        let unlock = SidecarPersonUnlock(check: { _, _, _ in Issue.record("the key asks by itself") }, chip: chip)
        let message = Data("a message".utf8)
        let words = "approve: share a link (request 4F7K)"
        #expect(unlock.askKey("a key", message: message, words: words, answer: SdkSidecarPersonUnlockAnswer()) != nil)
        chip.signed.wait()
        #expect(chip.signs == [["a key", "a message", words]])
        let without = SidecarPersonUnlock(check: { _, _, _ in }, chip: nil)
        #expect(without.askKey("a key", message: message, words: words, answer: SdkSidecarPersonUnlockAnswer()) == nil)
    }

    @Test func namesTheSystemsReasonByItsCode() {
        #expect(SidecarPersonUnlock.code(of: LAError(.userCancel)) == Int64(LAError.Code.userCancel.rawValue))
        #expect(SidecarPersonUnlock.code(of: LAError(.passcodeNotSet)) == Int64(LAError.Code.passcodeNotSet.rawValue))
        #expect(SidecarPersonUnlock.code(of: NSError(domain: NSOSStatusErrorDomain, code: -128)) == 0)
        #expect(SidecarPersonUnlock.code(of: nil) == 0)
    }
}

#endif
