//
//  DeleteAccountSignIns.swift
//  URnetwork
//
//  The sign-ins at other companies that go with the account (DESIGN 7.5). Only
//  the person's own devices hold them, so nothing can end them once the
//  account is gone: the question before a deletion names them, and the app has
//  them ended before it asks for the deletion. The sdk reads them, ends them
//  and says when the account may go.
//

import SwiftUI
import URnetworkSdk

/// What the question says of them, and which of its buttons work.
struct DeleteAccountSignIns: Equatable {
    struct SignIn: Equatable, Identifiable {
        let id: String
        /// the connection's name, or the company's
        let name: String
        let account: String
        /// where the person removes the access themselves, nil for none
        let page: URL?
    }

    /// an SdkSidecarAccountSignIns*. No sidecar is open here: there is none
    var stateId = SdkSidecarAccountSignInsNone
    var signIns: [SignIn] = []
    var canDelete = true
    var canDeleteAnyway = false

    var isReading: Bool { stateId == SdkSidecarAccountSignInsReading }

    /// The question's lines, none where nothing goes.
    var lines: [String] {
        let head: String
        switch stateId {
        case SdkSidecarAccountSignInsListed, SdkSidecarAccountSignInsEnding:
            head = sidecarText("delete_account_connections")
        case SdkSidecarAccountSignInsNotEnded: head = sidecarText("delete_account_connections_not_ended")
        case SdkSidecarAccountSignInsUnread: return [sidecarText("delete_account_connections_check_failed")]
        default: return []
        }
        // a paragraph of its own under the question
        return [([head] + signIns.map(\.line)).joined(separator: "\n")]
    }

    /// Those with a page that the person visits, once each page.
    var pages: [SignIn] {
        var seen = Set<URL>()
        return signIns.filter { $0.page.map { seen.insert($0).inserted } ?? false }
    }
}

extension DeleteAccountSignIns.SignIn {
    var line: String {
        account.isEmpty
            ? sidecarName(name) : sidecarText("delete_account_connections_row", sidecarName(name), sidecarAddress(account))
    }
}

extension DeleteAccountSignIns {
    init(_ snapshot: SdkSidecarAccountSignInsSnapshot) {
        stateId = snapshot.stateId
        signIns = sidecarValues(snapshot.signIns?.len(), { snapshot.signIns?.get($0) }) {
            SignIn(id: $0.repoId, name: $0.name, account: $0.account, page: URL(string: $0.pageUrl))
        }
        canDelete = snapshot.canDelete
        canDeleteAnyway = snapshot.canDeleteAnyway
    }
}

/// Reads and ends them for the question of one deletion.
@MainActor
final class DeleteAccountSignInsModel: ObservableObject {
    @Published private(set) var shown = DeleteAccountSignIns()

    private var controller: SdkSidecarAccountSignInsViewController?
    private var sub: SdkSubProtocol?
    /// told once they were read
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Returns once they were read, before the question opens. A device with no
    /// open sidecar holds none.
    func read(_ source: SidecarSource?) async {
        close()
        guard let source, let controller = source.sidecar.openAccountSignInsViewController(source.api) else { return }
        self.controller = controller
        sub = controller.add(Listener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.changed() }
            }
        })
        controller.start()
        changed()
        guard shown.isReading else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// The person pressed Delete: whether the account may go now. The question
    /// is asked again where it may not.
    func end(anyway: Bool) async -> Bool {
        guard let controller else { return true }
        let mayDelete = await withCheckedContinuation { continuation in
            controller.end(anyway, callback: Answer { continuation.resume(returning: $0) })
        }
        changed()
        return mayDelete
    }

    private func changed() {
        guard let snapshot = controller?.getSnapshot() else { return }
        shown = DeleteAccountSignIns(snapshot)
        if !shown.isReading {
            goOn()
        }
    }

    private func goOn() {
        let told = waiting
        waiting = []
        told.forEach { $0.resume() }
    }

    private func close() {
        sub?.close()
        sub = nil
        controller?.close()
        controller = nil
        shown = DeleteAccountSignIns()
        goOn()
    }

    deinit {
        sub?.close()
        controller?.close()
    }

    /// Hears each change, on an sdk thread.
    private final class Listener: NSObject, SdkSidecarAccountSignInsListenerProtocol {
        private let changed: () -> Void
        init(_ changed: @escaping () -> Void) { self.changed = changed }
        func accountSignInsChanged() { changed() }
    }

    /// The one answer to a press. A controller that is closed gives none, and
    /// then nothing is deleted.
    private final class Answer: NSObject, SdkSidecarAccountSignInsCallbackProtocol {
        private let lock = NSLock()
        private var answer: ((Bool) -> Void)?
        init(_ answer: @escaping (Bool) -> Void) { self.answer = answer }
        deinit { take()?(false) }
        func result(_ mayDelete: Bool) { take()?(mayDelete) }

        private func take() -> ((Bool) -> Void)? {
            lock.withLock {
                defer { answer = nil }
                return answer
            }
        }
    }
}
