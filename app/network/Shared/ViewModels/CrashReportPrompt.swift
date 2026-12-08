//
//  CrashReportPrompt.swift
//  URnetwork
//
//  Asks at the next start whether to send the crash report (owner,
//  2026-12-08: "Store the recent crash reports by default, and then on next
//  start if there are any stored, ask the user if they want to send.").
//
//  The sdk decides all of it (crash_reports.go,
//  crash_report_view_controller.go). Its CrashReportStore keeps the app's
//  recent crash and hang reports in a directory of the app's own, and
//  AppExitDiagnostics hands it every MetricKit diagnostic payload. Its
//  CrashReportViewController says when the dialog shows: a crash report waits
//  and the api has a session to send it with, so signed out it waits for one.
//  A hang never asks by itself; it goes with the answer about a crash. Send
//  sends the reports the dialog asked about, then forgets them, and Don't send
//  forgets them: either way they are never asked about again. Closed without
//  an answer, the dialog asks again at the next start.
//
//  The app only hands the store the payloads, opens the controller, draws its
//  dialog and calls its actions: CrashReportPrompt mirrors the controller's
//  snapshot on the main actor, and CrashReportPromptDialog draws it on the
//  root view of every app (NetworkApp). Nothing else in the app sends a
//  report, and no setting turns any of it on or off: nothing leaves the
//  device unless the user answers Send.
//

import Foundation
import SwiftUI
import URnetworkSdk

/**
 * The crash report dialog of the app's run: the sdk's
 * CrashReportViewController, its snapshot mirrored on the main actor.
 *
 * NetworkApp opens the store at launch, before the MetricKit subscriber
 * starts, and keeps this for the process. Once the first screen shows, the
 * network space's api opens a controller on the store and starts it: the
 * controller sends with that api, which holds the signed-in client's
 * session. A replaced space closes the controller, whose api closes with its
 * space, and the new space's api opens the next. The app's quit closes it.
 *
 * The controller's calls return at once (the sdk reads, writes and sends on
 * goroutines of its own), so they run on the main actor. A listener's hop
 * reads the controller's newest snapshot, not the one it was handed, so a
 * late delivery never replaces a newer one, and a hop for a closed controller
 * changes nothing.
 */
@MainActor
final class CrashReportPrompt: ObservableObject {

    /// the root view shows the dialog: the sdk's ShowPrompt
    @Published private(set) var showPrompt = false

    // nil where the app keeps no reports: hosted unit tests and a rejected
    // hardware test launch
    private let store: SdkCrashReportStore?
    private var controller: SdkCrashReportViewController?
    private var listenerSub: SdkSubProtocol?
    // the first screen showed
    private var shown = false
    // the network space whose api the controller is on, by identity: each
    // read of a space's api is a new proxy of its one api
    private var networkSpace: SdkNetworkSpace?
    // each close advances it, so a hop for a closed controller is dropped
    private var generation = 0

    init(store: SdkCrashReportStore?) {
        self.store = store
    }

    /// The launch argument every UI test passes (networkUITests,
    /// networkUITestsLaunchTests): a UI test's app keeps no crash reports and
    /// never shows the crash report dialog, which would cover what the test
    /// drives. The hardware startup lane passes its own argument
    /// (HardwareNoVPNLaunchContract.launchArgument), which counts too.
    static let uiTestLaunchArgument = "--urnetwork-ui-test"

    /// Whether the app was launched by a UI test.
    static func launchedByUITest(_ arguments: [String]) -> Bool {
        arguments.contains(uiTestLaunchArgument) || arguments.contains(HardwareNoVPNLaunchContract.launchArgument)
    }

    /// The store of the app's crash and hang reports: Application
    /// Support/crash-reports, a directory of the app's own that it keeps
    /// across launches, not the app group container, since only the app
    /// process uses it. Nil without one.
    ///
    /// The reports stay on the device until the user answers Send (the
    /// privacy policy: "the app keeps the most recent reports on your device
    /// only"), so the directory is left out of the device's backups: iOS backs
    /// Application Support up to iCloud and to a computer otherwise.
    static func openStore() -> SdkCrashReportStore? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        var directory = base.appendingPathComponent("crash-reports", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var backup = URLResourceValues()
        backup.isExcludedFromBackup = true
        try? directory.setResourceValues(backup)
        #if os(macOS)
        let platform = SdkEventPlatformMacos
        #else
        // iPhone and iPad, and the iOS app on a Mac
        let platform = SdkEventPlatformIos
        #endif
        return SdkNewCrashReportStore(directory.path(percentEncoded: false), platform)
    }

    /// The first screen showed, with the network space the app uses then.
    func screenShown(networkSpace: SdkNetworkSpace?) {
        shown = true
        follow(networkSpace: networkSpace)
    }

    /// The network space the app uses: once the first screen showed, a space
    /// opens a controller on its api and starts it; none, or another space,
    /// closes the one open first.
    func follow(networkSpace: SdkNetworkSpace?) {
        guard shown, networkSpace !== self.networkSpace else {
            return
        }
        close()
        self.networkSpace = networkSpace
        guard let store, let api = networkSpace?.getApi(),
              let controller = api.openCrashReportViewController(store) else {
            return
        }
        self.controller = controller
        let generation = self.generation
        listenerSub = controller.add(CrashReportListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update(generation: generation)
                }
            }
        })
        controller.start()
        update(generation: generation)
    }

    /// The dialog's Send: the sdk sends the reports it asked about, then
    /// forgets them. The controller takes the answer before it returns, so
    /// the dialog goes at once.
    func send() {
        controller?.send()
        update(generation: generation)
    }

    /// The dialog's Don't send: the sdk forgets the reports it asked about,
    /// unsent.
    func dontSend() {
        controller?.dontSend()
        update(generation: generation)
    }

    /// Drops the listener, then closes the controller, and the dialog with it.
    func close() {
        generation += 1
        networkSpace = nil
        listenerSub?.close()
        listenerSub = nil
        controller?.close()
        controller = nil
        if showPrompt {
            showPrompt = false
        }
    }

    private func update(generation: Int) {
        guard generation == self.generation, let controller else {
            return
        }
        let next = controller.getSnapshot()?.showPrompt ?? false
        if next != showPrompt {
            showPrompt = next
        }
    }
}

/// The controller's listener, calling a closure on an sdk goroutine.
private final class CrashReportListener: NSObject, SdkCrashReportListenerProtocol {
    private let callback: @Sendable () -> Void

    init(_ callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func crashReportChanged(_ snapshot: SdkCrashReportSnapshot?) {
        callback()
    }
}

/**
 * The crash report dialog on the root view of every app: shown while the
 * sdk's snapshot says, with Send and Don't send, which answer through the
 * controller. Only a button answers it; Escape on macOS is Don't send, the
 * cancel button, as in the app's other dialogs.
 *
 * It also ties the controller to the app's scope: the controller opens once
 * the first screen shows, follows the network space, and closes at the
 * app's quit. Applied in each window, which shares the one prompt.
 */
struct CrashReportPromptDialog: ViewModifier {
    @ObservedObject var prompt: CrashReportPrompt
    let deviceManager: DeviceManager

    func body(content: Content) -> some View {
        content
            .alert(
                String(localized: "The app closed unexpectedly. Send the crash report to help us fix it?"),
                isPresented: Binding(
                    get: { prompt.showPrompt },
                    // the sdk takes the dialog away with the answer
                    set: { _ in }
                )
            ) {
                Button(String(localized: "Send")) {
                    prompt.send()
                }
                Button(String(localized: "Don't send"), role: .cancel) {
                    prompt.dontSend()
                }
            }
            .onAppear {
                prompt.screenShown(networkSpace: deviceManager.networkSpace)
            }
            .onReceive(deviceManager.$networkSpace) { networkSpace in
                prompt.follow(networkSpace: networkSpace)
            }
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                prompt.close()
            }
            #else
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                prompt.close()
            }
            #endif
    }
}
