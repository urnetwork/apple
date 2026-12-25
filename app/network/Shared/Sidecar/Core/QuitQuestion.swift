//
//  QuitQuestion.swift
//  URnetwork
//
//  The one thing the Mac app asks before it quits (owner decision 1260): an
//  enclave is being made in the person's own cloud and can't be finished
//  later. Whatever else is under way goes on at the next start, or says there
//  that it stopped, so the app quits without a word.
//

#if os(macOS)

import AppKit

@MainActor
final class QuitQuestion {
    static let shared = QuitQuestion()

    /// Quitting now loses an enclave.
    var losesEnclave: @MainActor () -> Bool = { false }

    private let ask: @MainActor () -> Bool
    private let terminate: @MainActor () -> Void
    /// the person's yes to the quit that is on its way
    private var isAnswered = false

    init(
        ask: @escaping @MainActor () -> Bool = QuitQuestion.askInAlert,
        terminate: @escaping @MainActor () -> Void = { NSApplication.shared.terminate(nil) }
    ) {
        self.ask = ask
        self.terminate = terminate
    }

    /// Whether the app may quit. Asked before anything of the quit is done, so
    /// that "Keep open" keeps the connection too.
    func isAllowed() -> Bool {
        !losesEnclave() || ask()
    }

    /// Quits after `isAllowed`, without asking a second time.
    func quit() {
        isAnswered = true
        terminate()
        // a quit that is on its way took the answer; one that never came
        // leaves none for the next
        isAnswered = false
    }

    /// The same for every quit that macOS asks about: the Dock's, a logout, a
    /// restart and a shutdown too.
    func mayTerminate() -> Bool {
        defer { isAnswered = false }
        return isAnswered || isAllowed()
    }

    static func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = sidecarText("quit_enclave_title")
        alert.informativeText = sidecarText("quit_enclave_line")
        alert.addButton(withTitle: sidecarText("quit_keep_open"))
        // Return keeps it open: a quit is never one key away
        alert.addButton(withTitle: sidecarText("quit_anyway")).hasDestructiveAction = true
        return alert
    }

    private static func askInAlert() -> Bool {
        // the app may be in the menu bar alone
        NSApplication.shared.activate(ignoringOtherApps: true)
        return makeAlert().runModal() == .alertSecondButtonReturn
    }
}

#endif
