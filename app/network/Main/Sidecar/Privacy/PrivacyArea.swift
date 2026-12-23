//
//  PrivacyArea.swift
//  URnetwork
//
//  What leaves the network, and what was agreed to (Settings).
//

import SwiftUI

enum PrivacyRoute: Hashable {
    case privacy
    /// what each service can see, for the person and for their network
    case disclosures
}

struct PrivacyArea: View {
    let route: PrivacyRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .privacy:
            SidecarComing(title: sidecarText("private_title"))
        case .disclosures:
            SidecarComing(title: sidecarText("disclosures_title"))
        }
    }
}
