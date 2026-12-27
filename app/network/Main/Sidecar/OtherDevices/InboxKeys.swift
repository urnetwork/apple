//
//  InboxKeys.swift
//  URnetwork
//
//  What may lose its keys for good with a device: a shared inbox, the Team's
//  record, or what was moved into a project (sdk, sidecar_inbox_keys.go). The
//  removal of a device and of a person, a change of role and a sign-out each
//  name them before they are asked.
//

import SwiftUI
import URnetworkSdk

struct InboxKeysLoss: Equatable {
    /// an SdkSidecarInboxKind*
    let kindId: String
    /// an SdkSidecarInboxKeys*
    let keysId: String
    /// a project's, "" where this device doesn't know it
    var name = ""

    static func all(_ list: SdkSidecarInboxKeysLossList?) -> [Self] {
        sidecarValues(list?.len(), { list?.get($0) }) { .init(kindId: $0.kindId, keysId: $0.keysId, name: $0.name) }
    }
}

enum InboxKeysWords {
    static func title(_ loss: InboxKeysLoss) -> String {
        guard loss.name.isEmpty else { return loss.name }
        switch loss.kindId {
        case SdkSidecarInboxKindAdmin: return sidecarText("inbox_keys_admin")
        case SdkSidecarInboxKindRecord: return sidecarText("inbox_keys_record")
        case SdkSidecarInboxKindMoved: return sidecarText("inbox_keys_moved")
        default: return sidecarText("inbox_keys_group")
        }
    }

    /// What becomes of it, and what to do first.
    static func effect(_ loss: InboxKeysLoss) -> String {
        guard loss.kindId != SdkSidecarInboxKindMoved else { return moved(loss.keysId) }
        switch loss.keysId {
        case SdkSidecarInboxKeysWaiting: return sidecarText("inbox_keys_waiting")
        case SdkSidecarInboxKeysNobody: return sidecarText("inbox_keys_nobody")
        case SdkSidecarInboxKeysUnhanded: return sidecarText("inbox_keys_unhanded")
        default: return sidecarText("inbox_keys_others")
        }
    }

    /// Of a project that came from another network.
    private static func moved(_ keysId: String) -> String {
        switch keysId {
        case SdkSidecarInboxKeysWaiting: return sidecarText("inbox_keys_moved_waiting")
        case SdkSidecarInboxKeysNobody: return sidecarText("inbox_keys_moved_nobody")
        case SdkSidecarInboxKeysUnread: return sidecarText("inbox_keys_moved_unread")
        default: return sidecarText("inbox_keys_moved_others")
        }
    }

    /// All that is said of them, which the person reads before a yes.
    static func lines(_ losses: [InboxKeysLoss]) -> [String] {
        losses.map { title($0) + "\n" + effect($0) }
    }
}

/// Each of them, whole.
struct InboxKeysRows: View {
    let losses: [InboxKeysLoss]

    var body: some View {
        KitGroup {
            ForEach(Array(losses.enumerated()), id: \.offset) { _, loss in
                KitRow(title: InboxKeysWords.title(loss), supporting: InboxKeysWords.effect(loss), isWhole: true)
            }
        }
    }
}
