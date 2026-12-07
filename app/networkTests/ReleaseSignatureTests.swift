//
//  ReleaseSignatureTests.swift
//  networkTests
//
//  The updater's release-signature decision (ReleaseSignature) maps the
//  sdk's check (connect/releasesig, SdkCheckReleaseSignatures) to the
//  update's outcome. The sdk's own rules are tested in Go; here a stand-in
//  check answers. test-release-signature_test.go runs the same cases with
//  swiftc, without Xcode.
//

import XCTest
import Foundation
@testable import URnetwork

final class ReleaseSignatureTests: XCTestCase {

    let assetName = "URnetwork-2026.12.4-1112000000-macos.zip"
    let fileHex = String(repeating: "ab", count: 32)

    struct Refused: LocalizedError {
        var errorDescription: String? { "both signatures are demanded: ed25519 good, ml-dsa-87 missing" }
    }

    func stand(_ result: Result<ReleaseSignature.Checked, Error>) -> ReleaseSignature.Check {
        return { _, _, _, _, _ in try result.get() }
    }

    func testTheSdkVouchesForTheFile() {
        let checked = ReleaseSignature.verify(
            tag: "v2026.12.4-1112000000", sums: Data(), signature: Data(), signatures: Data(), assetName: assetName,
            actualHex: fileHex.uppercased(), check: stand(.success(.init(sha256: fileHex, log: "ed25519 good"))))
        XCTAssertEqual(checked.outcome, .verified)
        XCTAssertEqual(checked.log, "ed25519 good")
    }

    func testTheSdkGetsTheVersionAndAllThreeFiles() {
        var seen: [String?] = []
        let check: ReleaseSignature.Check = { version, fileName, sums, sig, sigs in
            seen = [version, fileName, sums.map { String(decoding: $0, as: UTF8.self) },
                    sig.map { String(decoding: $0, as: UTF8.self) }, sigs.map { String(decoding: $0, as: UTF8.self) }]
            return .init(sha256: self.fileHex, log: "")
        }
        _ = ReleaseSignature.verify(
            tag: "v2026.12.4-1112000000", sums: Data("s".utf8), signature: Data("g".utf8), signatures: nil,
            assetName: assetName, actualHex: fileHex, check: check)
        XCTAssertEqual(seen, ["2026.12.4-1112000000", assetName, "s", "g", nil])
    }

    func testUnsignedContinuesWhenTheSdkAllowsIt() {
        let checked = ReleaseSignature.verify(
            tag: "v2026.12.4-1112000000", sums: nil, signature: nil, signatures: nil, assetName: assetName,
            actualHex: fileHex, check: stand(.success(.init(sha256: "", log: ""))))
        XCTAssertEqual(checked.outcome, .unsigned)
    }

    func testARefusalByTheSdkRefusesWithItsReason() {
        let checked = ReleaseSignature.verify(
            tag: "v2026.12.4-1112000000", sums: Data(), signature: Data(), signatures: nil, assetName: assetName,
            actualHex: fileHex, check: stand(.failure(Refused())))
        guard case .refused(let reason) = checked.outcome else {
            return XCTFail("not refused: \(checked.outcome)")
        }
        XCTAssertTrue(reason.contains("ml-dsa-87 missing"), reason)
    }

    func testAFileTheListDoesNotVouchForIsRefused() {
        let checked = ReleaseSignature.verify(
            tag: "v2026.12.4-1112000000", sums: Data(), signature: Data(), signatures: Data(), assetName: assetName,
            actualHex: String(repeating: "cd", count: 32), check: stand(.success(.init(sha256: fileHex, log: ""))))
        XCTAssertFalse(checked.outcome.allowsInstall)
    }
}
