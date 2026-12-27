//
//  WaitingController.swift
//  URnetwork
//
//  A device that waits to be let into its network, as the sdk's controller has
//  it (sidecar_waiting_view_controller.go).
//

import Foundation
import URnetworkSdk

extension WaitingScreen: SidecarScreenValue {}

final class WaitingController: SidecarScreenController {
    private let waiting: SdkSidecarWaitingViewController

    init?(_ source: SidecarSource) {
        guard let waiting = source.sidecar.openWaitingViewController(source.api) else { return nil }
        self.waiting = waiting
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = waiting.add(WaitingChanges(changed))
        return { sub?.close() }
    }

    func start() { waiting.start() }
    func stop() { waiting.stop() }
    func close() { waiting.close() }

    func read(after held: WaitingScreen?) -> WaitingScreen? {
        guard let snapshot = waiting.getSnapshot() else { return nil }
        return WaitingScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            byId: snapshot.byId,
            codeId: snapshot.codeId,
            errorId: snapshot.errorId,
            wordPosition: snapshot.codeWordPosition,
            isOffline: snapshot.offline,
            safetyNumber: snapshot.safetyNumber,
            urCommand: snapshot.urCommand,
            canEnterCode: snapshot.canEnterCode,
            canLookAgain: snapshot.canLookAgain,
            isLooking: snapshot.looking,
            codeWaitHours: snapshot.codeWaitHours,
            codeNeedsAdmin: snapshot.codeNeedsAdmin,
            codeAt: sidecarDate(millis: snapshot.codeAtMillis),
            codeUntil: sidecarDate(millis: snapshot.codeUntilMillis),
            codesUsed: snapshot.codesUsed,
            hasOldDevice: snapshot.hasOldDevice,
            isKeyRefused: snapshot.keyRefused
        )
    }

    // MARK: what the person does. Each returns at once

    func setOffline(_ isOffline: Bool) { waiting.setOffline(isOffline) }
    func lookAgain() { waiting.lookAgain() }

    /// The words as they were typed. The sdk copies the bytes, which are wiped
    /// here after the call.
    func enter(code: String) {
        var words = Data(code.utf8)
        waiting.enterCode(words)
        words.resetBytes(in: 0..<words.count)
    }
}

/// The controller's listener, on an sdk thread.
private final class WaitingChanges: NSObject, SdkSidecarWaitingViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func waitingChanged() {
        changed()
    }
}
