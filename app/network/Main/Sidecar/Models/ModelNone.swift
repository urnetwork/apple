//
//  ModelNone.swift
//  URnetwork
//
//  A person who has no model (DESIGN-UI T1, T4): why URnetwork offers them
//  none, and what gives them one. It is a state and no error.
//

import SwiftUI
import URnetworkSdk

struct ModelNone {
    struct Way: Identifiable {
        /// an SdkSidecarNoModelWay*
        let id: String
        /// the model to download, by its row's id and by its title, "" for
        /// another way
        let modelId: String
        let modelName: String
        let byteCount: Int64
        /// a part of it is on this device already
        let isStarted: Bool
    }

    /// an SdkSidecarNoModel*
    let whyId: String
    /// in the order to show them, and only what this device can offer now
    let ways: [Way]
}

extension ModelNone {
    init(_ none: SdkSidecarNoModel) {
        whyId = none.whyId
        ways = sidecarValues(none.ways?.len(), { none.ways?.get($0) }) {
            Way(
                id: $0.wayId, modelId: $0.model, modelName: $0.modelName, byteCount: $0.byteCount, isStarted: $0.started
            )
        }
    }
}

enum ModelNoneWords {
    /// A cause that this build doesn't know is one that couldn't be read.
    static func why(_ whyId: String) -> String {
        switch whyId {
        case SdkSidecarNoModelNoneYet: return sidecarText("model_none_yet")
        case SdkSidecarNoModelNetworkRules: return sidecarText("model_none_network_rules")
        case SdkSidecarNoModelOwnSettings: return sidecarText("model_none_own_settings")
        default: return sidecarText("model_none_unread")
        }
    }

    /// Nil for a way that this build doesn't know.
    static func way(_ wayId: String) -> String? {
        switch wayId {
        case SdkSidecarNoModelWayDownload: return sidecarText("model_none_download")
        case SdkSidecarNoModelWayPlans: return sidecarText("model_none_plans")
        case SdkSidecarNoModelWayComputer: return sidecarText("model_none_computer")
        default: return nil
        }
    }
}

/// One way to a model, which leads to a page or, with `act`, is done here.
struct ModelNoneRow: View {
    let way: ModelNone.Way
    var act: KitAction?
    var onOpen: (() -> Void)?

    var body: some View {
        if let title = ModelNoneWords.way(way.id) {
            KitRow(
                title: title,
                supporting: KitRules.facts([
                    way.modelName.isEmpty ? nil : way.modelName,
                    way.byteCount == 0 ? nil : sidecarSize(way.byteCount),
                ]),
                end: act.map { .act($0) } ?? .go(),
                isWhole: true,
                action: onOpen
            )
        }
    }
}
