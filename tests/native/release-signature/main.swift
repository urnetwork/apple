// Runs the direct updater's release-signature decision (ReleaseSignature)
// and the offer it reads its files from (ReleaseSelection), with a stand-in
// for the sdk's check. test-release-signature_test.go compiles and runs it.
import Foundation

var failures = 0
func expect(_ condition: Bool, _ message: String) {
    if !condition {
        print("FAIL: \(message)")
        failures += 1
    }
}

struct SdkRefused: LocalizedError {
    var errorDescription: String? { "both signatures are demanded: ed25519 good, ml-dsa-87 missing" }
}

let hex = String(repeating: "ab", count: 32)
let name = "URnetwork-2026.12.4-1112000000-macos.zip"
let sums = Data("sums".utf8)
let sig = Data("sig".utf8)
let sigs = Data("sigs".utf8)

var seen: [String] = []
func stand(_ result: Result<ReleaseSignature.Checked, Error>) -> ReleaseSignature.Check {
    return { version, fileName, sums, sig, sigs in
        seen = [version, fileName, sums.map { String(decoding: $0, as: UTF8.self) } ?? "nil",
                sig.map { String(decoding: $0, as: UTF8.self) } ?? "nil", sigs.map { String(decoding: $0, as: UTF8.self) } ?? "nil"]
        return try result.get()
    }
}

// the sdk vouches for the file: verified, in any case of hex; the sdk gets the
// version without the v, the file's name, and all three files
var checked = ReleaseSignature.verify(tag: "v2026.12.4-1112000000", sums: sums, signature: sig, signatures: sigs,
    assetName: name, actualHex: hex.uppercased(), check: stand(.success(.init(sha256: hex, log: "ed25519 good, ml-dsa-87 good"))))
expect(checked.outcome == .verified, "a file the sdk vouches for: \(checked.outcome)")
expect(checked.log == "ed25519 good, ml-dsa-87 good", "the sdk's log is passed on: \(checked.log)")
expect(seen == ["2026.12.4-1112000000", name, "sums", "sig", "sigs"], "what the sdk was given: \(seen)")

// a release without .sigs: nil reaches the sdk, which decides
_ = ReleaseSignature.verify(tag: "v2026.12.4-1112000000", sums: sums, signature: sig, signatures: nil,
    assetName: name, actualHex: hex, check: stand(.success(.init(sha256: hex, log: ""))))
expect(seen.last == "nil", "a missing .sigs must reach the sdk as nil: \(seen)")

// unsigned, and the sdk's policy lets it through
checked = ReleaseSignature.verify(tag: "v2026.12.4-1112000000", sums: nil, signature: nil, signatures: nil,
    assetName: name, actualHex: hex, check: stand(.success(.init(sha256: "", log: "not signed"))))
expect(checked.outcome == .unsigned, "unsigned: \(checked.outcome)")

// the sdk refuses (a stripped ML-DSA-87 signature in a later state): refused, with its reason
checked = ReleaseSignature.verify(tag: "v2026.12.4-1112000000", sums: sums, signature: sig, signatures: nil,
    assetName: name, actualHex: hex, check: stand(.failure(SdkRefused())))
if case .refused(let reason) = checked.outcome {
    expect(reason.contains("ml-dsa-87 missing"), "the sdk's reason is kept: \(reason)")
} else {
    expect(false, "a refusal by the sdk must refuse the update: \(checked.outcome)")
}

// the sdk vouches for another hash: refused
checked = ReleaseSignature.verify(tag: "v2026.12.4-1112000000", sums: sums, signature: sig, signatures: sigs,
    assetName: name, actualHex: String(repeating: "cd", count: 32), check: stand(.success(.init(sha256: hex, log: ""))))
expect(!checked.outcome.allowsInstall, "a file the signed list does not vouch for: \(checked.outcome)")

// the offer carries the .sigs address when the release has one
func release(_ names: [String]) -> Release {
    Release(tag: "v2026.12.4-1112000000", draft: false, prerelease: false, assets: names.map {
        ReleaseAsset(name: $0, url: "https://example.test/\($0)", digest: $0 == name ? "sha256:" + hex : nil)
    })
}
let running = ReleaseVersion.running(shortVersion: "2026.11.28", buildVersion: "1111314070")
switch ReleaseSelection.select(releases: [release([name, "SHA256SUMS", "SHA256SUMS.sig", "SHA256SUMS.sigs"])], running: running) {
case .available(let offer):
    expect(offer.signaturesURL?.absoluteString == "https://example.test/SHA256SUMS.sigs", "signaturesURL: \(String(describing: offer.signaturesURL))")
    expect(offer.sumsURL?.absoluteString == "https://example.test/SHA256SUMS", "sumsURL: \(String(describing: offer.sumsURL))")
default:
    expect(false, "no offer")
}
switch ReleaseSelection.select(releases: [release([name, "SHA256SUMS", "SHA256SUMS.sig"])], running: running) {
case .available(let offer):
    expect(offer.signaturesURL == nil, "an older release has no .sigs")
default:
    expect(false, "no offer for an older release")
}

if failures != 0 {
    exit(1)
}
print("PASS release-signature")
