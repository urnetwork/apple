// SPDX-License-Identifier: MPL-2.0
//
//  SdkStorageBackup.swift
//  URnetwork
//
//  The sdk's storage stays out of backups (owner, 2026-12-18: "Yes, exclude
//  from backup"). Each directory the apps hand the sdk as its storage holds
//  every network space's sign-in token (.auth_state), the device's keys
//  (.device_local_key_material, .extender_key) and the local state:
//  - the app's documents directory (DeviceManager), iOS and macOS, App Store
//    and direct download;
//  - the tunnel's documents directory (PacketTunnelProvider): the iOS and App
//    Store Mac app extension's own container, and the direct-download system
//    extension's, which runs as root;
//  - the Mac app provider's directory (AppProviderHost).
//  Until 2026-12-18 iCloud backup, Finder and iTunes backups and Time Machine
//  copied them, and a restore onto another device brought the first device's
//  sign-in and keys with it. Android keeps the same storage out of backups and
//  device transfer (xml/data_extraction_rules); Windows and Linux keep it in
//  local, machine-only directories.
//
//  Before the sdk opens one of these directories, the directory and every item
//  already in it are marked excluded from backup (isExcludedFromBackup), at
//  every launch:
//  - the directory's own mark keeps out what the sdk writes later, a file it
//    replaces by rename included: Foundation reports an excluded directory's
//    contents excluded, and Time Machine and iOS backups leave them out;
//  - each item's own mark keeps out what an earlier build wrote whatever a
//    backup reads, and a file replaced since the last launch is marked again.
//    An item is marked even when its directory's mark already covers it, as
//    only an item's own mark goes where the item goes.
//  A restored device signs in again, as on Android. The keychain items the
//  tunnel keeps (TunnelProfileSecrets) are this-device-only already.
//
//  A mark that fails is counted, and the storage still opens: the next launch
//  marks again.
//

import Foundation

enum SdkStorageBackup {

    struct Outcome {
        /// Items marked, the directory included.
        let markedCount: Int
        /// Items that could not be listed or marked.
        let failedCount: Int
    }

    /// Marks the directory at `directoryPath`, the exact path the sdk is handed,
    /// and everything in it, hidden files included, excluded from backup. A
    /// missing directory is created first, so it is marked before the sdk's
    /// first write.
    @discardableResult
    static func exclude(directoryPath: String) -> Outcome {
        let fileManager = FileManager.default
        let directory = URL(fileURLWithPath: directoryPath, isDirectory: true)
        var markedCount = 0
        var failedCount = 0

        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let mark = { (item: URL) in
            var item = item
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            do {
                try item.setResourceValues(values)
                markedCount += 1
            } catch {
                failedCount += 1
            }
        }

        // a shallow listing with no options lists hidden files, which every sdk
        // file is; a link is never descended
        mark(directory)
        var pendingDirectories = [directory]
        let listedKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        while let parent = pendingDirectories.popLast() {
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(at: parent, includingPropertiesForKeys: listedKeys, options: [])
            } catch {
                failedCount += 1
                continue
            }
            for child in children {
                mark(child)
                let kind = try? child.resourceValues(forKeys: Set(listedKeys))
                if kind?.isDirectory == true && kind?.isSymbolicLink != true {
                    pendingDirectories.append(child)
                }
            }
        }

        return Outcome(markedCount: markedCount, failedCount: failedCount)
    }
}
