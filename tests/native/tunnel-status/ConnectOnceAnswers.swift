// Answers report sequences with the fixture's once per connect decision
// (URnetworkSdk.swift's SdkTunnelConnectOnce), for
// test-tunnel-status-observer_test.go to compare with the sdk's own
// (tunnel_connect_once.go). Built alone, so its top level is its main.
//
// Input: the first line is the alphabet, space separated status=connectTime
// pairs; each line after it is one sequence of reports, a letter per report
// ("a" is the alphabet's first pair), made to a new decision. Output: a line
// per sequence, with 1 for a report that acts and 0 for one that does not.
import Foundation
import URnetworkSdk

guard let alphabetLine = readLine() else {
    fputs("no alphabet\n", stderr)
    exit(2)
}
let alphabet: [(status: String, connectTimeUnixMilli: Int64)] = alphabetLine.split(separator: " ").map { pair in
    let parts = pair.split(separator: "=", maxSplits: 1)
    guard parts.count == 2, let connectTimeUnixMilli = Int64(parts[1]) else {
        fputs("bad alphabet pair \(pair)\n", stderr)
        exit(2)
    }
    return (status: String(parts[0]), connectTimeUnixMilli: connectTimeUnixMilli)
}
var answers = ""
while let line = readLine() {
    guard let once = SdkNewTunnelConnectOnce() else {
        fputs("no decision\n", stderr)
        exit(2)
    }
    for letter in line.unicodeScalars {
        let index = Int(letter.value) - Int(("a" as Unicode.Scalar).value)
        guard 0 <= index && index < alphabet.count else {
            fputs("bad letter \(letter)\n", stderr)
            exit(2)
        }
        let report = alphabet[index]
        answers += once.report(report.status, connectTimeUnixMilli: report.connectTimeUnixMilli) ? "1" : "0"
    }
    answers += "\n"
}
FileHandle.standardOutput.write(answers.data(using: .utf8)!)
