// SPDX-License-Identifier: MPL-2.0
//
// Driver of test-sdk-storage-backup_test.go: the production exclusion of the
// sdk's storage from backups (SdkStorageBackup.swift), on a synthetic storage
// tree laid out as the sdk lays out its own (a manager file at the root, one
// directory per network space, hidden files only). Each item's mark is read
// back from a fresh URL and from the extended attribute Time Machine reads.

import Foundation

var checks = 0
var failures: [String] = []

func expect(_ condition: Bool, _ what: String) {
    checks += 1
    if !condition {
        failures.append(what)
    }
}

func finish(_ scenario: String) -> Never {
    if failures.isEmpty {
        print("sdk storage backup, \(scenario): \(checks) checks passed")
        exit(0)
    }
    print("sdk storage backup, \(scenario): failed: \(failures.joined(separator: "; "))")
    exit(1)
}

// synthetic, test-only contents
let spaceDirectory = "network_spaces/api.example/default"
let storageFiles: [String: String] = [
    ".network_spaces": #"{"network_spaces":[{"key":{"host_name":"api.example","env_name":""}}]}"#,
    "\(spaceDirectory)/.auth_state": #"{"by_jwt":"c3ludGhldGljLWp3dA"}"#,
    "\(spaceDirectory)/.device_local_key_material": "c3ludGhldGljLWtleS1tYXRlcmlhbA",
    "\(spaceDirectory)/.extender_key": "c3ludGhldGljLWV4dGVuZGVyLWtleQ",
    "\(spaceDirectory)/.connect_location": #"{"name":"synthetic"}"#,
]

let backupExcludeAttribute = "com.apple.metadata:com_apple_backup_excludeItem"

func makeRoot() -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("sdk-storage-backup-\(UUID().uuidString)", isDirectory: true)
    return root
}

func write(_ root: URL, _ relative: String, _ contents: String) {
    let file = root.appendingPathComponent(relative)
    try! FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! contents.write(to: file, atomically: false, encoding: .utf8)
}

/// Every item under `root`, hidden ones included, as paths relative to it.
func items(_ root: URL) -> [String] {
    var relatives: [String] = []
    let enumerator = FileManager.default.enumerator(atPath: root.path)
    while let relative = enumerator?.nextObject() as? String {
        relatives.append(relative)
    }
    return relatives.sorted()
}

/// The mark as Foundation reads it, from a URL that holds no cached value.
func excluded(_ path: String) -> Bool {
    let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isExcludedFromBackupKey])
    return values?.isExcludedFromBackup == true
}

/// The mark as Time Machine reads it.
func excludeAttribute(_ path: String) -> Bool {
    0 < getxattr(path, backupExcludeAttribute, nil, 0, 0, XATTR_NOFOLLOW)
}

func expectExcluded(_ path: String, _ what: String) {
    expect(excluded(path), "\(what) is backed up")
    expect(excludeAttribute(path), "\(what) carries no \(backupExcludeAttribute)")
}

let scenario = CommandLine.arguments.dropFirst().first ?? ""
switch scenario {
case "earlier-build":
    // the storage an earlier build left: nothing in it is marked
    let root = makeRoot()
    for (relative, contents) in storageFiles {
        write(root, relative, contents)
    }
    defer { try? FileManager.default.removeItem(at: root) }
    let before = items(root)
    expect(!excluded(root.path), "the synthetic root starts marked")
    expect(before.allSatisfy { !excluded(root.appendingPathComponent($0).path) }, "the synthetic tree starts marked")

    let outcome = SdkStorageBackup.exclude(directoryPath: root.path)

    expectExcluded(root.path, "the storage root")
    for relative in before {
        expectExcluded(root.appendingPathComponent(relative).path, relative)
    }
    // the hidden files the sign-in token and device keys are in, by name
    for relative in storageFiles.keys {
        expect(before.contains(relative), "\(relative) was not listed")
    }
    expect(outcome.markedCount == before.count + 1, "marked \(outcome.markedCount) of \(before.count + 1)")
    expect(outcome.failedCount == 0, "failed \(outcome.failedCount)")
    finish(scenario)

case "next-launch":
    // a launch after the sdk replaced a file by rename and added one
    let root = makeRoot()
    for (relative, contents) in storageFiles {
        write(root, relative, contents)
    }
    defer { try? FileManager.default.removeItem(at: root) }
    SdkStorageBackup.exclude(directoryPath: root.path)

    let authState = root.appendingPathComponent("\(spaceDirectory)/.auth_state")
    let replacement = root.appendingPathComponent("\(spaceDirectory)/.auth_state.tmp")
    try! #"{"by_jwt":"c3ludGhldGljLWp3dC0y"}"#.write(to: replacement, atomically: false, encoding: .utf8)
    _ = rename(replacement.path, authState.path)
    write(root, "network_spaces/api.example/staging/.auth_state", #"{"by_jwt":"c3ludGhldGljLWp3dC0z"}"#)
    // the replaced file lost its own mark, and its directory's mark still
    // covers it and the new file
    expect(!excludeAttribute(authState.path), "a file replaced by rename kept its own mark")
    expect(excluded(authState.path), "a file replaced by rename in an excluded directory is backed up")
    expect(excluded(root.appendingPathComponent("network_spaces/api.example/staging/.auth_state").path), "a new file in an excluded directory is backed up")
    expectExcluded(root.appendingPathComponent(spaceDirectory).path, "the space directory after a replace")

    let outcome = SdkStorageBackup.exclude(directoryPath: root.path)

    expectExcluded(authState.path, "the replaced .auth_state")
    let after = items(root)
    for relative in after {
        expectExcluded(root.appendingPathComponent(relative).path, relative)
    }
    expect(after.contains("network_spaces/api.example/staging/.auth_state"), "the new file was not listed")
    expect(outcome.markedCount == after.count + 1, "marked \(outcome.markedCount) of \(after.count + 1)")
    expect(outcome.failedCount == 0, "failed \(outcome.failedCount)")
    finish(scenario)

case "first-launch":
    // a root the sdk has not made yet is made and marked before its first write
    let root = makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outcome = SdkStorageBackup.exclude(directoryPath: root.path)
    var isDirectory: ObjCBool = false
    expect(FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory) && isDirectory.boolValue, "the root was not made")
    expectExcluded(root.path, "the new storage root")
    expect(outcome.markedCount == 1 && outcome.failedCount == 0, "marked \(outcome.markedCount), failed \(outcome.failedCount)")
    finish(scenario)

default:
    print("unknown scenario \(scenario)")
    exit(2)
}
