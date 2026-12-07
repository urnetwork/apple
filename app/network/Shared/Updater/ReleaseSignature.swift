//
//  ReleaseSignature.swift
//  URnetwork
//
//  The second, release-level signature check of the direct-download
//  updater. A release attaches
//    SHA256SUMS       lines `<64 hex>  <asset name>`
//    SHA256SUMS.sig   the Ed25519 signature of SHA256SUMS (older apps read it)
//    SHA256SUMS.sigs  every signature of SHA256SUMS: Ed25519 and ML-DSA-87
//  The sdk's CheckReleaseSignatures (connect/releasesig) checks them with the
//  keys and the policy built into the sdk, the same rule as every other Go
//  updater: what it demands, and what it only logs, is decided there. This
//  file only maps its answer to the update's outcome: the downloaded file must
//  have the hash the signed list gives it.
//
//  This is in addition to the asset digest and the code-signing /
//  notarization checks, never instead of them.
//
//  Pure: the sdk's check is passed in, so the tests (test-release-signature_test.go)
//  run this without the sdk.
//

import Foundation

enum ReleaseSignature {

    static let sumsAssetName = "SHA256SUMS"
    static let signatureAssetName = "SHA256SUMS.sig"
    static let signaturesAssetName = "SHA256SUMS.sigs"

    /// What the sdk's check found.
    struct Checked: Equatable {
        /// The hash (lowercase hex) the signed SHA256SUMS gives for the file,
        /// or "" for an unsigned release the sdk's policy lets through on the
        /// digest alone.
        let sha256: String
        /// Lines for the log: what was signed, and how it was checked.
        let log: String
    }

    /// The sdk's check: (release version, file name, SHA256SUMS, .sig,
    /// .sigs; nil for a file the release does not have). It throws, with the
    /// reason, when the update must be refused.
    typealias Check = (String, String, Data?, Data?, Data?) throws -> Checked

    enum Outcome: Equatable {
        /// Signed, and the file's hash matches its signed line.
        case verified
        /// Not signed, and the sdk's policy lets it through: continue (log it).
        case unsigned
        /// Refuse the update, with the reason.
        case refused(String)

        var allowsInstall: Bool {
            switch self {
            case .verified, .unsigned: return true
            case .refused: return false
            }
        }
    }

    /// Decide the release-signature check.
    /// - tag: the release's tag; its version (without the v) is in every file name.
    /// - assetName: the downloaded file's name as it appears in SHA256SUMS.
    /// - actualHex: the downloaded file's SHA-256 (hex, any case).
    /// Returns the outcome and the sdk's log lines.
    static func verify(
        tag: String,
        sums: Data?,
        signature: Data?,
        signatures: Data?,
        assetName: String,
        actualHex: String,
        check: Check
    ) -> (outcome: Outcome, log: String) {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let checked: Checked
        do {
            checked = try check(version, assetName, sums, signature, signatures)
        } catch {
            return (.refused("the release signatures do not check: \(describe(error))"), "")
        }
        if checked.sha256.isEmpty {
            return (.unsigned, checked.log)
        }
        guard checked.sha256 == actualHex.lowercased() else {
            return (.refused("\(assetName) does not match its signed \(sumsAssetName) line"), checked.log)
        }
        return (.verified, checked.log)
    }

    private static func describe(_ error: Error) -> String {
        let nsError = error as NSError
        return nsError.localizedDescription.isEmpty ? "\(error)" : nsError.localizedDescription
    }
}
