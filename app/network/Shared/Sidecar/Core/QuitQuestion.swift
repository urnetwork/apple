//
//  QuitQuestion.swift
//  URnetwork
//
//  What the Mac app asks before it quits: an enclave is being made in the
//  person's own cloud and can't be finished later (owner decision 1260), or a
//  mail is still being sent and waits until the app is open again (1319).
//  Whatever else is under way goes on at the next start, or says there that it
//  stopped, so the app quits without a word. Closing the window isn't a quit.
//

#if os(macOS)

import AppKit

/// What a quit now would cost.
struct QuitCost: Equatable {
    /// an enclave that is being made is lost
    var losesEnclave = false
    /// a mail that is being sent waits
    var stopsMail = false

    var isNothing: Bool { self == QuitCost() }

    /// The enclave's where both are true: it is the one that is lost.
    var title: String {
        losesEnclave ? sidecarText("quit_enclave_title") : sidecarText("quit_mail_title")
    }

    /// A paragraph for each.
    var text: String {
        [
            losesEnclave ? sidecarText("quit_enclave_line") : nil,
            stopsMail ? sidecarText("quit_mail_line") : nil,
        ].compactMap { $0 }.joined(separator: "\n\n")
    }
}

@MainActor
final class QuitQuestion {
    static let shared = QuitQuestion()

    var cost: @MainActor () -> QuitCost = { QuitCost() }

    private let ask: @MainActor (QuitCost) -> Bool
    private let terminate: @MainActor () -> Void
    /// the person's yes to the quit that is on its way
    private var isAnswered = false

    init(
        ask: @escaping @MainActor (QuitCost) -> Bool = QuitQuestion.askInAlert,
        terminate: @escaping @MainActor () -> Void = { NSApplication.shared.terminate(nil) }
    ) {
        self.ask = ask
        self.terminate = terminate
    }

    /// Whether the app may quit. Asked before anything of the quit is done, so
    /// that "Keep open" keeps the connection too.
    func isAllowed() -> Bool {
        let cost = cost()
        return cost.isNothing || ask(cost)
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

    static func makeAlert(_ cost: QuitCost) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = cost.title
        alert.informativeText = cost.text
        alert.addButton(withTitle: sidecarText("quit_keep_open"))
        // Return keeps it open: a quit is never one key away
        alert.addButton(withTitle: sidecarText("quit_anyway")).hasDestructiveAction = true
        return alert
    }

    private static func askInAlert(_ cost: QuitCost) -> Bool {
        // the app may be in the menu bar alone
        NSApplication.shared.activate(ignoringOtherApps: true)
        return makeAlert(cost).runModal() == .alertSecondButtonReturn
    }
}

#endif
