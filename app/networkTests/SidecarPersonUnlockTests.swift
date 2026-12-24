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
 * The Mac's unlock over a prompt that stands in for the system's: it shows
 * the core's words as they are, and names each end of it by the system's own
 * code. The prompt itself, with Touch ID and the password, needs a real Mac.
 */
struct SidecarPersonUnlockTests {

    private final class Prompt: PersonUnlockPrompt {
        var words: [String] = []
        var endCount = 0

        func ask(_ words: String, _ reply: @escaping (_ isUnlocked: Bool, _ error: Error?) -> Void) {
            self.words.append(words)
        }

        func end() { endCount += 1 }
    }

    @Test func asksOnceForEachCallAndEndsItsOwn() throws {
        var prompts: [Prompt] = []
        let unlock = SidecarPersonUnlock {
            prompts.append(Prompt())
            return prompts[prompts.count - 1]
        }
        let first = try #require(unlock.ask("approve: send mail (request 4F7K)", answer: SdkSidecarPersonUnlockAnswer()))
        _ = try #require(unlock.ask("approve: send mail (request 9Q2M)", answer: SdkSidecarPersonUnlockAnswer()))
        #expect(prompts.map(\.words) == [["approve: send mail (request 4F7K)"], ["approve: send mail (request 9Q2M)"]])
        first.cancel()
        #expect(prompts.map(\.endCount) == [1, 0])
    }

    @Test func asksNothingWithoutWords() {
        let unlock = SidecarPersonUnlock {
            Issue.record("a prompt that says nothing")
            return Prompt()
        }
        #expect(unlock.ask("", answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.ask(nil, answer: SdkSidecarPersonUnlockAnswer()) == nil)
        #expect(unlock.ask("approve: send mail", answer: nil) == nil)
    }

    @Test func namesTheSystemsReasonByItsCode() {
        #expect(SidecarPersonUnlock.code(of: LAError(.userCancel)) == Int64(LAError.Code.userCancel.rawValue))
        #expect(SidecarPersonUnlock.code(of: LAError(.passcodeNotSet)) == Int64(LAError.Code.passcodeNotSet.rawValue))
        #expect(SidecarPersonUnlock.code(of: NSError(domain: NSOSStatusErrorDomain, code: -128)) == 0)
        #expect(SidecarPersonUnlock.code(of: nil) == 0)
    }
}

#endif
