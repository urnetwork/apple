//
//  FillSettingsController.swift
//  URnetwork
//
//  Burner, Fill in other apps: whether the system asks Burner to fill, and what
//  fills now (sdk, sidecar_fill_settings_view_controller.go). It is of this
//  device and not of a sidecar, so the app's host opens it.
//

import Foundation
import URnetworkSdk

struct FillSettingsScreen: SidecarScreenValue, Equatable {
    var version: Int64 = 0
    /// an SdkSidecarFill* state, "" until it is known
    var stateId = ""
    /// an SdkSidecarFillProblem* value, "" for none
    var problemId = ""
    var loginCount = 0
    var checkedAt: Date?
    var isCut = false
    var waitingCount = 0
    var canTurnOn = false

    /// No row leads to what can't be here.
    var isThere: Bool { !stateId.isEmpty && stateId != SdkSidecarFillUnavailable }
}

final class FillSettingsController: SidecarScreenController {
    private let fill: SdkSidecarFillSettingsViewController

    init(_ fill: SdkSidecarFillSettingsViewController) {
        self.fill = fill
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = fill.add(FillSettingsChanged(changed))
        return { sub?.close() }
    }

    func start() { fill.start() }
    func stop() { fill.stop() }
    func close() { fill.close() }

    func read(after held: FillSettingsScreen?) -> FillSettingsScreen? {
        fill.getSnapshot().map(FillSettingsScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { fill.refresh() }
    func turnOn() { fill.turnOn() }
}

extension FillSettingsScreen {
    init(_ snapshot: SdkSidecarFillSettingsSnapshot) {
        version = snapshot.version
        stateId = snapshot.stateId
        problemId = snapshot.problemId
        loginCount = snapshot.loginCount
        checkedAt = sidecarDate(millis: snapshot.checkedAtMillis)
        isCut = snapshot.moreLogins
        waitingCount = snapshot.waitingCount
        canTurnOn = snapshot.canTurnOn
    }
}

/// How the sdk calls back, on a thread of its own.
private final class FillSettingsChanged: NSObject, SdkSidecarFillSettingsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func fillSettingsViewChanged() { changed() }
}
