//
//  PrivacyArea.swift
//  URnetwork
//
//  What leaves the network, and what was agreed to (Settings).
//

import SwiftUI

enum PrivacyRoute: Hashable {
    case privacy
    case personalDisclosures
    case networkDisclosures
}

struct PrivacyArea: View {
    let route: PrivacyRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .privacy:
            SidecarComing(title: sidecarText("private_title"))
        case .personalDisclosures:
            SidecarComing(title: sidecarText("settings_personal_disclosures"))
        case .networkDisclosures:
            SidecarComing(title: sidecarText("network_disclosures_title"))
        }
    }
}
