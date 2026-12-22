//
//  BundledUrStarter.swift
//  URnetwork
//
//  Direct-download macOS build only (`DIRECT_DOWNLOAD`): starts the `ur` this app carries, whose daemon the
//  sidecar screens attach to (sidecar DESIGN.md 18.4). The sdk decides when: pass one to
//  SdkSidecarDaemon.setStarter and it is asked where no daemon answers, a bounded number of times.
//
//  This build is sandboxed, so a process it ran itself would be too, and ur could not reach the person's
//  repositories, keychain items or state. The system opens Contents/Helpers/ur.app instead, as it opens any
//  app: outside this sandbox, as the person signed in, with ur.app's own signature and entitlements. The
//  system gives it no arguments from a sandboxed app; ur knows by its place in this bundle what it was opened
//  for (sidecar cli/cmd_app_daemon.go, urOpenedArgs). SMAppService is no way to do it: since macOS 14.2 a
//  sandboxed app registers only a sandboxed agent.
//
//  The App Store build carries no ur and compiles none of this. It attaches to a daemon the person runs.
//

#if os(macOS) && DIRECT_DOWNLOAD

import AppKit
import URnetworkSdk

final class BundledUrStarter: NSObject, SdkSidecarDaemonStarterProtocol {

    /// Whether the system could be asked. Whether a daemon came of it is the sdk's to see. Called off the main thread.
    func startUr() -> Bool {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ur.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: helper.path) else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.hides = true
        configuration.promptsUserIfNeeded = false
        // this bundle's own ur, never one the person installed: they share a bundle id
        configuration.allowsRunningApplicationSubstitution = false
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: helper, configuration: configuration) { _, _ in
        }
        return true
    }
}

#endif
