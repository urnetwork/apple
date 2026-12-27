//
//  ConnectedServicesArea.swift
//  URnetwork
//
//  The services the Bot may use for the person (Settings).
//

import SwiftUI

enum ConnectedServicesRoute: Hashable {
    case home
    /// what an agent asked for, chosen for the person to look at and connect
    case asked(AskedService)
}

/// The service that an agent asked for, as the sdk's ChooseAsked takes it, or
/// the label of the person's connection that it wants more of.
struct AskedService: Hashable {
    let serviceId: String
    let featureIds: String
    /// "" for a new connection
    let connection: String
}

struct ConnectedServicesArea: View {
    let route: ConnectedServicesRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            ConnectedServicesView(asked: nil) { open(.calendars(.setAgain(key: $0))) }
        case .asked(let asked):
            ConnectedServicesView(asked: asked) { open(.calendars(.setAgain(key: $0))) }
        }
    }
}
