//
//  ModelsArea.swift
//  URnetwork
//
//  The models the network may run and who serves them (DESIGN-UI T49, T60 to
//  T62; Settings).
//

import SwiftUI

enum ModelsRoute: Hashable {
    case providers
    /// the providers, at one of them (T60), or at the question whether to stop
    /// it
    case provider(String, isStopAsked: Bool = false)
    case models
    /// who can read the work, with a switch for each tier (T86)
    case tiers
    /// the models for a type of task (T4)
    case picker(taskId: String)
    /// the models' settings at how the calls to a provider's models leave
    /// (T24)
    case exits(ModelExitsAt)
    /// who reviews what every agent sends (T69)
    case reviewer
    /// finds the settings that suit a model
    case tuning
}

struct ModelsArea: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let route: ModelsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .providers:
            ModelProvidersView()
        case .provider(let provider, let isStopAsked):
            ModelProvidersView(provider: provider, isStopAsked: isStopAsked)
        case .models:
            ModelSettingsView(links: links)
        case .tiers:
            ModelTiersView()
        case .exits(let exits):
            ModelSettingsView(exits: exits, links: links)
        case .reviewer:
            BotReviewerView(of: .everyone)
        case .tuning:
            TuningView(openSupport: { deepLinkRouter.open(.place(.support([]))) })
        case .picker(let taskId):
            ModelPickerView(target: ModelPickerTarget(task: taskId), links: ModelPickerLinks(
                plans: { open(.plans(.home)) },
                computers: { deepLinkRouter.open(.place(.bot([.harnesses()]))) },
                google: { open(.plans(.google)) },
                tiers: { open(.models(.tiers)) },
                providers: { open(.models(.providers)) },
                key: { open(.plans($0.isEmpty ? .home : .key($0))) },
                canSendToSessions: true
            ))
        }
    }

    private var links: ModelSettingsLinks {
        ModelSettingsLinks(
            picker: { open(.models(.picker(taskId: $0))) },
            tiers: { open(.models(.tiers)) },
            plans: { open(.plans(.home)) },
            reviewer: { open(.models(.reviewer)) },
            tuning: { open(.models(.tuning)) }
        )
    }
}
