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
    /// the same page, at the approval that a notice named
    case waiting(approvalId: String)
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
        case .waiting(let approvalId):
            PendingApprovalsView(open: open, approvalId: approvalId)
        case .automatic:
            AutoApprovalsView()
        case .lasting:
            LastingApprovalsView()
        }
    }
}
