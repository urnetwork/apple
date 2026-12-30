//
//  OtherDevicesArea.swift
//  URnetwork
//
//  Reviewing the network's other devices (Settings).
//

import SwiftUI

enum OtherDevicesRoute: Hashable {
    case home
    /// the request of one device that waits, by the request's id and the
    /// device's
    case approval(approvalId: String, sidecarId: String)
    /// the removal that answers an alarm, by the alarm's id and its device's:
    /// it would lose files, which that page shows before it asks
    case alarm(alarmId: String, deviceKey: String)
    /// what removed devices had deleted, for the person to say
    case removedDeletions
    /// what they had erased of the conversations
    case hiddenTexts
}

struct OtherDevicesArea: View {
    let route: OtherDevicesRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            OtherDevicesView(open: open)
        case .alarm(let alarmId, let deviceKey):
            OtherDevicesView(open: open, alarm: .init(id: alarmId, deviceKey: deviceKey))
        case .approval(let approvalId, let sidecarId):
            DeviceApprovalView(approvalId: approvalId, sidecarId: sidecarId, open: open)
        case .removedDeletions:
            RemovedDeletionsView(onLeave: open.back)
        case .hiddenTexts:
            HiddenTextsView(onLeave: open.back)
        }
    }
}
