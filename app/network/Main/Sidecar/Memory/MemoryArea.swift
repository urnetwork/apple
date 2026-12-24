//
//  MemoryArea.swift
//  URnetwork
//
//  What the Bot remembers, and its default mentor (DESIGN-UI T30, T31;
//  Settings).
//

import SwiftUI

enum MemoryRoute: Hashable {
    case memory
    case defaultMentor
}

struct MemoryArea: View {
    let route: MemoryRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .memory:
            MemoryView()
        case .defaultMentor:
            AmplifiersView(agentId: "") { open(.memory(.memory)) }
        }
    }
}
