//
//  SetUpController.swift
//  URnetwork
//
//  The first set-up, and the recovery code of a device that is set up, as the
//  sdk's controller has them (sidecar_set_up_view_controller.go).
//

import Foundation
import URnetworkSdk

extension SetUpScreen: SidecarScreenValue {}

final class SetUpController: SidecarScreenController {
    private let setUp: SdkSidecarSetUpViewController

    init?(_ source: SidecarSource) {
        guard let setUp = source.sidecar.openSetUpViewController(source.api) else { return nil }
        self.setUp = setUp
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = setUp.add(SetUpChanges(changed))
        return { sub?.close() }
    }

    func start() { setUp.start() }
    func stop() { setUp.stop() }
    func close() { setUp.close() }

    func read(after held: SetUpScreen?) -> SetUpScreen? {
        guard let snapshot = setUp.getSnapshot() else { return nil }
        return SetUpScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            codeId: snapshot.codeId,
            errorId: snapshot.errorId,
            limit: snapshot.limit.map(LimitLine.init),
            isOffline: snapshot.offline,
            // none where they went since the snapshot
            words: snapshot.hasWords ? setUp.words().map(sidecarStrings).flatMap(SetUpWords.init) : nil,
            isCodeOnly: snapshot.codeOnly,
            replacesCode: snapshot.replaces,
            canCreateCode: snapshot.canCreateCode,
            hasOwnStore: snapshot.ownStore,
            starterName: snapshot.starterName,
            codeMadeAt: sidecarDate(millis: snapshot.codeMadeMs)
        )
    }

    // MARK: what the person does. Each returns at once

    func setOffline(_ isOffline: Bool) { setUp.setOffline(isOffline) }
    /// Shows the words. Where the store is this device's own it sets up, once
    /// the device confirmed that the person is there.
    func begin() { setUp.setUp() }
    /// Once the device confirmed that the person is there, as `goWithout`.
    func wroteDown() { setUp.wroteDown() }
    func goWithout() { setUp.later() }
    /// The device couldn't confirm it.
    func notConfirmed() { setUp.notConfirmed() }
    func createCode() { setUp.createCode() }
}

/// The controller's listener, on an sdk thread.
private final class SetUpChanges: NSObject, SdkSidecarSetUpViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func setUpChanged() {
        changed()
    }
}
