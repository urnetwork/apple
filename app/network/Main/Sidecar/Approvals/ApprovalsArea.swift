//
//  ApprovalsArea.swift
//  URnetwork
//
//  What waits for an approval, and what is approved by itself (Settings).
//

import SwiftUI

enum ApprovalsRoute: Hashable {
    case pending
    case automatic
}

struct ApprovalsArea: View {
    let route: ApprovalsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .pending:
            SidecarComing(title: sidecarText("settings_pending_approvals"))
        case .automatic:
            SidecarComing(title: sidecarText("settings_auto_approval_title"))
        }
    }
}
