//
//  OtherDevicesArea.swift
//  URnetwork
//
//  Reviewing the network's other devices (Settings).
//

import SwiftUI

enum OtherDevicesRoute: Hashable {
    case home
}

struct OtherDevicesArea: View {
    let route: OtherDevicesRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("other_device_title"))
        }
    }
}
