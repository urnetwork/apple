//
//  ApprovalsArea.swift
//  URnetwork
//
//  What waits for an approval, and what is approved by itself or for
//  longer than one time (Settings).
//

import SwiftUI

enum ApprovalsRoute: Hashable {
    case pending
    case automatic
    case lasting
}

struct ApprovalsArea: View {
    let route: ApprovalsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .pending:
            PendingApprovalsView(open: open)
        case .automatic:
            AutoApprovalsView()
        case .lasting:
            LastingApprovalsView()
        }
    }
}
