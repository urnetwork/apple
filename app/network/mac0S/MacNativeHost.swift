//
//  MacNativeHost.swift
//  URnetwork
//
//  Where the app's program begins. A web browser starts the same program for
//  URnetwork's extension, with arguments of its own: that one asks the app that
//  runs, through the app group's folder, and ends with the browser's
//  connection. It opens no window, no log and nothing of the app's data.
//

#if os(macOS)
import AppKit
import URnetworkSdk

enum MacNativeHost {
    /// The process's exit code, nil where a person or macOS started the app.
    static func run(_ arguments: [String] = CommandLine.arguments) -> Int32? {
        guard let list = SdkNewStringList() else { return nil }
        arguments.dropFirst().forEach { list.add($0) }
        guard SdkIsSidecarNativeHost(list) else { return nil }
        guard let folder else { return 1 }
        return Int32(clamping: SdkRunSidecarNativeHostIn(list, folder.path, Opener()))
    }

    /// Both processes of the app reach it, and no other app does.
    static var folder: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DiagnosticsLogContract.appGroupIdentifier
        )
    }

    /// The person pressed Open in the extension. macOS starts the app as one of
    /// its own, so it goes on when the browser ends this process.
    private final class Opener: NSObject, SdkSidecarNativeHostAppProtocol {
        func openApp() -> Bool {
            let answered = DispatchSemaphore(value: 0)
            let answer = Answer()
            NSWorkspace.shared.openApplication(
                at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration()
            ) { app, _ in
                answer.set(app != nil)
                answered.signal()
            }
            return answered.wait(timeout: .now() + 10) == .success && answer.isOpen
        }
    }

    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var isSet = false

        var isOpen: Bool { lock.withLock { isSet } }

        func set(_ isOpen: Bool) {
            lock.withLock { isSet = isOpen }
        }
    }
}
#endif
