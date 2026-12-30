//
//  CloudArea.swift
//  URnetwork
//
//  Machines in the person's own cloud (DESIGN-UI CL1 to CL10).
//

import SwiftUI
import URnetworkSdk

enum CloudRoute: Hashable {
    /// a new machine, or with an id one that is being made. `purposeId` is an
    /// SdkSidecarCloudFor*
    case setup(purposeId: String, machineId: String)
    /// the machines, at one of them, "" for the list
    case machines(machineId: String)
}

struct CloudArea: View {
    let route: CloudRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .setup(let purposeId, let machineId):
            CloudSetupView(
                purposeId: purposeId, machineId: machineId,
                links: CloudSetupLinks(
                    approvals: { open(.approvals(.pending)) },
                    machines: { open(.cloud(.machines(machineId: $0))) },
                    // the machine is only named by now: the move to it is chosen there
                    moveStorage: { open(.storage(.moveTo(.device))) },
                    back: open.back
                )
            )
        case .machines(let machineId):
            CloudMachinesView(
                machineId: machineId,
                links: CloudMachinesLinks(
                    setup: { machineId, kindId in
                        open(.cloud(.setup(purposeId: CloudWords.purpose(ofKind: kindId), machineId: machineId)))
                    },
                    // off the machine that is to be deleted: no move stands yet
                    moveStorage: { open(.storage(.moveTo(.device))) }
                )
            )
        }
    }
}
