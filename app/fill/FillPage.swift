//
//  FillPage.swift
//  URnetworkFill
//
//  One request of the system's, as SwiftUI sees it. The library (sdk, fillkit)
//  has the page, its states and its rules; this opens it, publishes what it
//  shows on the main actor, and passes on what the person does.
//

import Foundation
import URnetworkFillSdk

/// What the page shows now.
struct FillShown: Equatable {
    struct Row: Equatable, Identifiable {
        let id: String
        let kindId: String
        let title: String
        let detail: String
        let isSelected: Bool
    }

    var version: Int64 = 0
    /// a FillkitState* value
    var stateId = FillkitStateStarting
    /// a FillkitProblem* value, "" for none
    var problemId = ""
    var isUnlocking = false
    var site = ""
    var rows: [Row] = []
    var hasMore = false
    var emptyId = ""
    var canSignUp = false
    var isOutOfAddresses = false
    var username = ""
    var password = ""
    var canConfirm = false
    var replaces = false
    var isWaitingForCode = false
}

@MainActor
final class FillPage: ObservableObject {
    @Published private(set) var shown = FillShown()

    let kindId: String
    /// once, as the request ends
    private let ended: (FillkitOutcome) -> Void
    private let request: FillkitRequest
    private let key: FillKey
    private let shared: FillShared?
    private var controller: FillkitController?
    private var isOver = false
    /// starts are off the main actor: the keychain may keep one waiting
    private let queue = DispatchQueue(label: "network.ur.fill", qos: .userInitiated)

    /// `site` is what the prompt names, "" for none.
    init(kindId: String, request: FillkitRequest, site: String, ended: @escaping (FillkitOutcome) -> Void) {
        self.kindId = kindId
        self.request = request
        self.ended = ended
        shared = FillShared()
        key = FillKey(shared?.keys, reason: FillWords.reason(site: site))
    }

    deinit {
        key.end()
        controller?.close()
    }

    /// Opens the request. `isConfirmed` is for one that the person has said yes
    /// to already, in the system's own words, and that shows no page.
    func start(isConfirmed: Bool = false) {
        guard controller == nil, !isOver else { return }
        // a build without the app group finds no copy there, and says so
        let folder = shared?.folder.path ?? ""
        let opening = FillOpening(folder: folder, keys: shared?.keys, key: key, request: request)
        queue.async { [weak self] in
            let controller = opening.open()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.isOver, let controller else {
                        controller?.close()
                        return
                    }
                    self.take(controller, isConfirmed: isConfirmed)
                }
            }
        }
    }

    private func take(_ controller: FillkitController, isConfirmed: Bool) {
        self.controller = controller
        self.isConfirmed = isConfirmed
        controller.setListener(FillChanged { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.read() }
            }
        })
        read()
        controller.start()
    }

    private var isConfirmed = false

    private func read() {
        guard !isOver, let snapshot = controller?.getSnapshot(), shown.version <= snapshot.version else { return }
        if snapshot.stateId == FillkitStateDone, let outcome = snapshot.outcome {
            end(outcome)
            return
        }
        let next = FillShown(snapshot)
        if next != shown {
            shown = next
        }
        guard isConfirmed else { return }
        switch next.stateId {
        case FillkitStateStarting:
            break
        case FillkitStateSave where next.canConfirm && next.problemId.isEmpty:
            controller?.confirm()
        default:
            // it can't be done without the person: the system shows the page
            end(nil)
        }
    }

    private func end(_ outcome: FillkitOutcome?) {
        guard !isOver else { return }
        isOver = true
        key.end()
        controller?.close()
        controller = nil
        shown = FillShown(version: shown.version, stateId: FillkitStateDone)
        if let outcome {
            if outcome.kindId != FillkitOutcomeCanceled {
                // the app takes what was saved, or looks and finds nothing
                FillShared.tellSaved()
            }
            ended(outcome)
        } else {
            needsPerson?()
        }
    }

    /// For a request that was started as confirmed, and can't end by itself.
    var needsPerson: (() -> Void)?

    // MARK: what the person does. Each returns at once

    func unlock() { controller?.unlock() }
    func search(_ query: String) { controller?.search(query) }
    func choose(_ row: FillShown.Row) { controller?.choose(row.id) }
    func signUp() { controller?.signUp() }
    func back() { controller?.back() }
    func setUsername(_ username: String) { controller?.setUsername(username) }
    func setPassword(_ password: String) { controller?.setPassword(password) }
    func drawPassword() { controller?.drawPassword() }
    func confirm() { controller?.confirm() }

    func cancel() {
        guard let controller else {
            // nothing was opened yet, so nothing has to be let go of
            let outcome = FillkitOutcome()
            outcome.kindId = FillkitOutcomeCanceled
            outcome.reasonId = FillkitCancelPerson
            end(outcome)
            return
        }
        controller.cancel()
    }
}

/// What opens the library's controller, off the main actor. Unchecked: nobody
/// else touches the request once it is here.
private struct FillOpening: @unchecked Sendable {
    let folder: String
    let keys: FillKeys?
    let key: FillKey
    let request: FillkitRequest

    func open() -> FillkitController? {
        FillkitNewController(folder, keys?.stampKey(), key, request)
    }
}

/// How the library calls back, on a thread of its own.
private final class FillChanged: NSObject, FillkitListenerProtocol {
    private let heard: () -> Void

    init(_ heard: @escaping () -> Void) {
        self.heard = heard
    }

    func changed() { heard() }
}

private extension FillShown {
    init(_ snapshot: FillkitSnapshot) {
        version = snapshot.version
        stateId = snapshot.stateId
        problemId = snapshot.problemId
        isUnlocking = snapshot.unlocking
        site = snapshot.site
        rows = (0..<(snapshot.rows?.len() ?? 0)).compactMap { snapshot.rows?.get($0).map(Row.init) }
        hasMore = snapshot.moreRows
        emptyId = snapshot.emptyId
        canSignUp = snapshot.canSignUp
        isOutOfAddresses = snapshot.noNewAddress
        username = snapshot.username
        password = snapshot.password
        canConfirm = snapshot.canConfirm
        replaces = snapshot.replaces
        isWaitingForCode = snapshot.waitingForCode
    }
}

private extension FillShown.Row {
    init(_ row: FillkitRow) {
        id = row.id_
        kindId = row.kindId
        title = row.title
        detail = row.detail
        isSelected = row.selected
    }
}
