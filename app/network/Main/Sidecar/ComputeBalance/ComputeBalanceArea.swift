//
//  ComputeBalanceArea.swift
//  URnetwork
//
//  The network's compute balance and what it pays for (DESIGN-UI T7, T63 to
//  T66).
//

import SwiftUI

enum ComputeBalanceRoute: Hashable {
    case home
}

struct ComputeBalanceArea: View {
    let route: ComputeBalanceRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("account_compute_balance"), line: sidecarText("coming_compute_balance_line"))
        }
    }
}

/// What Account's row shows after its name: the balance, once it is read.
struct ComputeBalanceRowValue: View {
    var body: some View {
        EmptyView()
    }
}
