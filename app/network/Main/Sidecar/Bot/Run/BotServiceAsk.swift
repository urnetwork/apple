//
//  BotServiceAsk.swift
//  URnetwork
//
//  A service that an agent asks the person to connect: which one, what the
//  agent wants it for, and why. Connect opens the page of the connected
//  services with that chosen; the person's sign-in there answers the request.
//

import SwiftUI
import URnetworkSdk

struct BotServiceAsk {
    /// what the page of the connected services opens with
    let service: AskedService
    let serviceName: String
    /// what the agent wants to do with it
    let features: [ConnectedServicesScreen.Feature]
    /// the agent's own words
    let agentReason: String
    /// the session has read what others wrote
    let isTainted: Bool
}

extension BotServiceAsk {
    init(_ ask: SdkSidecarRunRequestService) {
        self.init(
            service: .init(serviceId: ask.serviceId, featureIds: ask.featureIds, connection: ask.connection),
            serviceName: ask.serviceName,
            features: ConnectedServicesScreen.features(ask.features),
            agentReason: ask.agentReason,
            isTainted: ask.tainted
        )
    }

    /// The agent wants more of a connection that the person has.
    private var isMore: Bool { !service.connection.isEmpty }

    var title: String {
        isMore
            ? sidecarText("bot_run_connect_more", sidecarName(service.connection))
            : sidecarText("bot_run_connect_title", sidecarName(serviceName))
    }

    var act: String { isMore ? sidecarText("add") : String(localized: "Connect") }
}

struct BotServiceAskCard: View {
    let ask: BotServiceAsk
    let decline: KitAction
    let onConnect: () -> Void

    var body: some View {
        KitPinned {
            KitAttention(
                title: ask.title, message: ask.isTainted ? sidecarText("private_outside") : nil, actions: []
            )
            if !ask.features.isEmpty {
                KitSection(title: sidecarText("connections_features")) {
                    KitRows(rows: ask.features) { KitRow(title: $0.words, isWhole: true) }
                }
            }
            if !ask.agentReason.isEmpty {
                KitSection(title: sidecarText("approval_field_agent_reason")) {
                    KitGroup { KitCardText(text: ask.agentReason, isExact: true) }
                }
            }
        } acts: {
            KitActions(actions: [KitAction(label: ask.act, run: onConnect), decline], menuLabel: ask.title)
        }
    }
}
