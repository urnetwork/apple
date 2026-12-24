//
//  SidecarPresenceKeysTests.swift
//  networkTests
//

import Foundation
import LocalAuthentication
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * This device's presence keys over a software key in the chip's place: what
 * each answer of the system is to the sdk, which tells the person why nothing
 * was approved. The Secure Enclave itself needs a real iPhone or Mac.
 */
struct SidecarPresenceKeysTests {

    /// P-256 keys in memory. The person says yes unless `refusal` is set.
    private final class SoftwareChip: SidecarPresenceChip {
        var keys: [String: SecKey] = [:]
        var isThere = true
        var checkRefusal: Error?
        var refusal: Error?
        /// the system drops nothing
        var isStuck = false
        var reasons: [String] = []

        func personCheckRefusal() -> Error? { checkRefusal }

        func create(_ name: String) throws -> Data {
            if let refusal { throw refusal }
            let attributes: [String: Any] = [
                kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                kSecAttrKeySizeInBits as String: 256,
            ]
            let key = try #require(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
            keys[name] = key
            let publicKey = try #require(SecKeyCopyPublicKey(key))
            return try #require(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
        }

        func has(_ name: String) throws -> Bool {
            if let refusal { throw refusal }
            return keys[name] != nil
        }

        func sign(_ name: String, _ message: Data, reason: String, in context: LAContext) throws -> Data {
            reasons.append(reason)
            if let refusal { throw refusal }
            guard let key = keys[name] else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecItemNotFound)) }
            return try #require(
                SecKeyCreateSignature(key, .ecdsaSignatureMessageX962SHA256, message as CFData, nil)
            ) as Data
        }

        func remove(_ name: String) {
            if !isStuck { keys[name] = nil }
        }
    }

    private func keys(_ chip: SoftwareChip) -> SidecarPresenceKeys {
        SidecarPresenceKeys(chip: chip) { actId, subjectId in "\(actId)/\(subjectId)" }
    }

    @Test func aKeyIsMadeUsedAndRemoved() throws {
        let chip = SoftwareChip()
        let keys = keys(chip)
        #expect(keys.presenceKeyReady() == SdkSidecarPresenceKeyOk)
        #expect(keys.findPresenceKey("one/01") == SdkSidecarPresenceKeyLost)

        let made = try #require(keys.createPresenceKey("one/01"))
        let point = try #require(made.value)
        #expect(made.statusId == SdkSidecarPresenceKeyOk)
        // SEC 1 uncompressed, as the core takes it
        #expect(point.count == 65 && point.first == 4)
        #expect(keys.findPresenceKey("one/01") == SdkSidecarPresenceKeyOk)

        let message = Data("the act".utf8)
        let signed = try #require(
            keys.sign(withPresenceKey: "one/01", actId: "approve", subjectId: "mail_send", message: message)
        )
        #expect(signed.statusId == SdkSidecarPresenceKeyOk)
        #expect(chip.reasons == ["approve/mail_send"])
        let publicKey = try #require(SecKeyCreateWithData(point as CFData, [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ] as CFDictionary, nil))
        #expect(SecKeyVerifySignature(
            publicKey, .ecdsaSignatureMessageX962SHA256, message as CFData, try #require(signed.value) as CFData, nil
        ))

        keys.removePresenceKey("one/01")
        #expect(keys.findPresenceKey("one/01") == SdkSidecarPresenceKeyLost)
        let gone = keys.sign(withPresenceKey: "one/01", actId: "", subjectId: "", message: message)
        #expect(gone?.statusId == SdkSidecarPresenceKeyLost && gone?.value == nil)
    }

    /// What the page says of a removal comes from there.
    @Test func aKeyThatDidNotGoIsStillFound() throws {
        let chip = SoftwareChip()
        chip.isStuck = true
        let keys = keys(chip)
        _ = try #require(keys.createPresenceKey("one/01"))
        keys.removePresenceKey("one/01")
        #expect(keys.findPresenceKey("one/01") == SdkSidecarPresenceKeyOk)
    }

    @Test func eachRefusalOfTheSystemHasItsReason() {
        let status: (OSStatus) -> Error = { NSError(domain: NSOSStatusErrorDomain, code: Int($0)) }
        let ends: [(Error, String)] = [
            (LAError(.userCancel), SdkSidecarPresenceKeyRefused),
            (LAError(.systemCancel), SdkSidecarPresenceKeyRefused),
            (LAError(.authenticationFailed), SdkSidecarPresenceKeyRefused),
            (LAError(.passcodeNotSet), SdkSidecarPresenceKeyNoPasscode),
            (LAError(.biometryLockout), SdkSidecarPresenceKeyLockedOut),
            (LAError(.notInteractive), SdkSidecarPresenceKeyFailed),
            (status(errSecUserCanceled), SdkSidecarPresenceKeyRefused),
            (status(errSecAuthFailed), SdkSidecarPresenceKeyRefused),
            (status(errSecItemNotFound), SdkSidecarPresenceKeyLost),
            // a locked phone is no lost key
            (status(errSecInteractionNotAllowed), SdkSidecarPresenceKeyFailed),
            (NSError(domain: "another", code: 1), SdkSidecarPresenceKeyFailed),
            (
                NSError(domain: "another", code: 1, userInfo: [NSUnderlyingErrorKey: LAError(.userCancel) as NSError]),
                SdkSidecarPresenceKeyRefused
            ),
        ]
        for (error, statusId) in ends {
            let chip = SoftwareChip()
            chip.refusal = error
            let answer = keys(chip).sign(withPresenceKey: "one/01", actId: "approve", subjectId: "", message: Data([1]))
            #expect(answer?.statusId == statusId, "\(error)")
            #expect(answer?.value == nil)
        }
    }

    @Test func aDeviceThatCanKeepOrCheckNothingSaysSo() {
        let chip = SoftwareChip()
        chip.checkRefusal = LAError(.passcodeNotSet)
        #expect(keys(chip).presenceKeyReady() == SdkSidecarPresenceKeyNoPasscode)
        chip.isThere = false
        #expect(keys(chip).presenceKeyReady() == SdkSidecarPresenceKeyUnsupported)
        // a read that failed says nothing of the key's loss
        chip.refusal = NSError(domain: NSOSStatusErrorDomain, code: Int(errSecInteractionNotAllowed))
        #expect(keys(chip).findPresenceKey("one/01") == SdkSidecarPresenceKeyFailed)
    }

    @Test func nothingIsAskedForNothing() {
        let chip = SoftwareChip()
        #expect(keys(chip).sign(withPresenceKey: "one/01", actId: "", subjectId: "", message: nil)?.statusId == SdkSidecarPresenceKeyFailed)
        #expect(keys(chip).createPresenceKey("")?.statusId == SdkSidecarPresenceKeyFailed)
        #expect(chip.reasons.isEmpty && chip.keys.isEmpty)
    }
}
