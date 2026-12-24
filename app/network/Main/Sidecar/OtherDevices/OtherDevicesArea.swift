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
}

struct OtherDevicesArea: View {
    let route: OtherDevicesRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            OtherDevicesView(open: open)
        case .approval(let approvalId, let sidecarId):
            DeviceApprovalView(approvalId: approvalId, sidecarId: sidecarId, open: open)
        }
    }
}
