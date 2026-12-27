//
//  NetworkSharesWords.swift
//  URnetwork
//
//  What the page of the shares with other networks says. A name that somebody
//  else wrote stands apart in each sentence (sidecarName).
//

import Foundation
import URnetworkSdk

enum NetworkSharesWords {
    // MARK: a share

    static func network(_ name: String) -> String {
        name.isEmpty ? sidecarText("netshare_other_network") : sidecarName(name)
    }

    /// A name can be anybody's, so the network's id stands beside it where
    /// somebody decides.
    static func network(_ name: String, id: String) -> String {
        id.isEmpty ? network(name) : "\(network(name)) (\(sidecarAddress(id)))"
    }

    static func title(_ share: NetworkSharesScreen.Share) -> String { network(share.networkName) }

    static func id(_ share: NetworkSharesScreen.Share) -> String? {
        share.networkId.isEmpty ? nil : sidecarText("netshare_network_id", sidecarAddress(share.networkId))
    }

    /// In its row: where it stands, what is in it, and which network it is.
    static func row(_ share: NetworkSharesScreen.Share) -> String? {
        let lines = [KitRules.facts([state(share), reason(share), targets(share.targets)]), id(share)]
            .compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The first names, and how many more.
    private static func targets(_ targets: [NetworkSharesScreen.Target]) -> String? {
        guard let first = targets.first else { return nil }
        return KitRules.facts([name(first), 1 < targets.count ? "+\((targets.count - 1).formatted())" : nil])
    }

    static func state(_ share: NetworkSharesScreen.Share) -> String? {
        let name = network(share.networkName)
        switch share.stateId {
        case SdkSidecarNetworkShareStateInvited:
            return sidecarText("netshare_state_invited", date(share.inviteEndsAt))
        case SdkSidecarNetworkShareStateInvitedElsewhere: return sidecarText("netshare_state_invited_elsewhere")
        case SdkSidecarNetworkShareStateAccepted: return sidecarText("netshare_state_accepted", name)
        case SdkSidecarNetworkShareStateRefused: return sidecarText("netshare_state_refused")
        case SdkSidecarNetworkShareStateOn:
            return share.isTaken
                ? sidecarText("netshare_state_on_here", date(share.endsAt))
                : sidecarText("netshare_state_on", date(share.endsAt))
        case SdkSidecarNetworkShareStateUnfinished: return sidecarText("netshare_state_unfinished")
        case SdkSidecarNetworkShareStateWaiting: return sidecarText("netshare_state_waiting", name)
        case SdkSidecarNetworkShareStateReady: return sidecarText("netshare_state_ready")
        case SdkSidecarNetworkShareStatePaused: return sidecarText("netshare_state_paused")
        case SdkSidecarNetworkShareStateEnded: return sidecarText("netshare_state_ended")
        // a newer sdk's: the network's name says which it is
        default: return nil
        }
    }

    static func reason(_ share: NetworkSharesScreen.Share) -> String? {
        switch share.reasonId {
        case SdkSidecarNetworkShareReasonNoRoom: return sidecarText("netshare_reason_no_room")
        case SdkSidecarNetworkShareReasonTooLarge: return sidecarText("netshare_reason_too_large")
        case SdkSidecarNetworkShareReasonOwnPlan: return sidecarText("netshare_reason_own_plan")
        case SdkSidecarNetworkShareReasonOwnStanding: return sidecarText("netshare_reason_own_standing")
        case SdkSidecarNetworkShareReasonOtherNetwork: return sidecarText("netshare_reason_other_network")
        case SdkSidecarNetworkShareReasonRenewal:
            return sidecarText("netshare_reason_renewal", sidecarName(share.keyDeviceName))
        case SdkSidecarNetworkShareReasonTime: return sidecarText("netshare_reason_time")
        case SdkSidecarNetworkShareReasonEndedThere: return sidecarText("netshare_reason_ended_there")
        case SdkSidecarNetworkShareReasonEndedHere:
            return share.storageDeviceName.isEmpty
                ? sidecarText("netshare_reason_ended_here_unnamed")
                : sidecarText("netshare_reason_ended_here", sidecarName(share.storageDeviceName))
        case SdkSidecarNetworkShareReasonMakerLeft:
            // a paused one goes on once they are an admin again
            guard share.stateId == SdkSidecarNetworkShareStatePaused else {
                return sidecarText("netshare_reason_maker_left")
            }
            return sidecarText(
                share.isTaken ? "netshare_reason_accepter_no_admin" : "netshare_reason_maker_no_admin"
            )
        case SdkSidecarNetworkShareReasonAddressesChanged: return sidecarText("netshare_reason_addresses_changed")
        case SdkSidecarNetworkShareReasonTargetsGone: return sidecarText("netshare_reason_targets_gone")
        default: return nil
        }
    }

    /// It is on, and pauses soon without the device that keeps it going.
    static func due(_ share: NetworkSharesScreen.Share) -> String? {
        guard share.stateId == SdkSidecarNetworkShareStateOn, let dueAt = share.dueAt else { return nil }
        return sidecarText("netshare_due", date(dueAt), sidecarName(share.keyDeviceName))
    }

    static func date(_ date: Date?) -> String {
        date?.formatted(.dateTime.day().month(.abbreviated).hour().minute()) ?? ""
    }

    // MARK: a target

    /// Its own name; one without any goes by its device, and its address stands
    /// under it.
    static func name(_ target: NetworkSharesScreen.Target) -> String {
        if !target.name.isEmpty {
            return sidecarName(target.name)
        }
        if !target.deviceName.isEmpty {
            return sidecarName(target.deviceName)
        }
        return kind(target.kindId) ?? sidecarAddress(target.address)
    }

    /// What it is, on which device, and how it is reached.
    static func facts(_ target: NetworkSharesScreen.Target) -> String? {
        KitRules.facts([
            target.isGone ? sidecarText("netshare_target_gone") : nil,
            target.name.isEmpty && target.deviceName.isEmpty ? nil : kind(target.kindId),
            target.name.isEmpty || target.deviceName.isEmpty || target.deviceName == target.name
                ? nil : sidecarName(target.deviceName),
            target.address.isEmpty ? nil : sidecarAddress(target.address),
            target.protocolName.isEmpty ? nil : sidecarAddress(
                target.ports.isEmpty
                    ? target.protocolName.uppercased() : "\(target.protocolName.uppercased()) \(target.ports)"
            ),
        ])
    }

    private static func kind(_ id: String) -> String? {
        switch id {
        case SdkSidecarNetworkShareKindDevice: return sidecarText("netshare_kind_device")
        case SdkSidecarNetworkShareKindService: return sidecarText("netshare_kind_service")
        case SdkSidecarNetworkShareKindSubnet: return sidecarText("netshare_kind_subnet")
        default: return nil
        }
    }

    // MARK: an act

    static func act(_ id: String) -> String? {
        switch id {
        case SdkSidecarNetworkShareActTurnOn: return sidecarText("netshare_turn_on")
        case SdkSidecarNetworkShareActUse: return sidecarText("netshare_use")
        case SdkSidecarNetworkShareActEnd: return sidecarText("netshare_end")
        case SdkSidecarNetworkShareActWithdraw: return sidecarText("netshare_withdraw")
        case SdkSidecarNetworkShareActRemove: return String(localized: "Remove")
        default: return nil
        }
    }

    static func isDanger(_ id: String) -> Bool {
        id == SdkSidecarNetworkShareActEnd || id == SdkSidecarNetworkShareActWithdraw
    }

    /// What starts, or what ends and what stays.
    static func question(_ review: NetworkSharesScreen.Review) -> String? {
        switch review.actId {
        case SdkSidecarNetworkShareActTurnOn:
            return sidecarText(
                "netshare_turn_on_line", network(review.share.networkName, id: review.share.networkId)
            )
        case SdkSidecarNetworkShareActUse: return sidecarText("netshare_use_line")
        case SdkSidecarNetworkShareActEnd: return sidecarText("netshare_end_line")
        case SdkSidecarNetworkShareActWithdraw: return sidecarText("netshare_withdraw_line")
        case SdkSidecarNetworkShareActRemove: return sidecarText("netshare_remove_line")
        default: return nil
        }
    }

    /// What URnetwork's servers learn by it. Nil for nothing new.
    static func serversLearn(_ id: String) -> String? {
        switch id {
        case SdkSidecarNetworkShareServersLearnTurnOn: return sidecarText("netshare_servers_turn_on")
        case SdkSidecarNetworkShareServersLearnUse: return sidecarText("netshare_servers_use")
        default: return nil
        }
    }

    static func lifetime(_ id: String) -> String {
        switch id {
        case SdkSidecarNetworkShareLifetimeHour: return sidecarText("filelink_hour")
        case SdkSidecarNetworkShareLifetimeDay: return sidecarText("filelink_day")
        case SdkSidecarNetworkShareLifetimeWeek: return sidecarText("filelink_week")
        case SdkSidecarNetworkShareLifetimeMonth: return sidecarText("filelink_month")
        default: return id
        }
    }

    // MARK: a code that was entered

    /// Why it can't be accepted; nil while it can, or is read.
    static func look(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarNetworkShareLookReading, SdkSidecarNetworkShareLookReady: return nil
        case SdkSidecarNetworkShareLookNoCode: return sidecarText("netshare_no_code")
        case SdkSidecarNetworkShareLookOwn: return sidecarText("netshare_look_own")
        case SdkSidecarNetworkShareLookNoRoom: return sidecarText("netshare_look_no_room")
        case SdkSidecarNetworkShareLookTooLarge: return sidecarText("netshare_look_too_large")
        case SdkSidecarNetworkShareLookOffline: return sidecarText("netshare_offline")
        default: return sidecarText("netshare_no_code")
        }
    }

    // MARK: the page

    /// Why nothing can be given or taken here; the lists show all the same.
    static func blocked(_ id: String) -> String? {
        switch id {
        case SdkSidecarNetworkSharesBlockedNotAdmin: return sidecarText("netshare_blocked_not_admin")
        case SdkSidecarNetworkSharesBlockedDevice: return sidecarText("netshare_blocked_device")
        case SdkSidecarNetworkSharesBlockedPlan: return sidecarText("netshare_blocked_plan")
        case SdkSidecarNetworkSharesBlockedBetaOff: return sidecarText("coming_soon")
        default: return nil
        }
    }

    static func notice(_ notice: NetworkSharesScreen.Notice) -> String {
        switch notice.outcomeId {
        case SdkSidecarNetworkShareOutcomeInvited: return sidecarText("netshare_notice_invited")
        case SdkSidecarNetworkShareOutcomeAccepted: return sidecarText("netshare_notice_accepted")
        case SdkSidecarNetworkShareOutcomeOn: return sidecarText("netshare_notice_on")
        case SdkSidecarNetworkShareOutcomeUsing: return sidecarText("netshare_notice_using")
        case SdkSidecarNetworkShareOutcomeEnded: return sidecarText("netshare_notice_ended")
        case SdkSidecarNetworkShareOutcomeWithdrawn: return sidecarText("netshare_notice_withdrawn")
        case SdkSidecarNetworkShareOutcomeRemoved: return sidecarText("netshare_notice_removed")
        case SdkSidecarNetworkShareOutcomeChanged: return sidecarText("netshare_notice_changed")
        case SdkSidecarNetworkShareOutcomeNotConfirmed: return sidecarText("netshare_notice_not_confirmed")
        case SdkSidecarNetworkShareOutcomeNotAllowed: return sidecarText("team_reason_role")
        case SdkSidecarNetworkShareOutcomePlan: return sidecarText("netshare_blocked_plan")
        case SdkSidecarNetworkShareOutcomeStanding: return sidecarText("netshare_reason_own_standing")
        case SdkSidecarNetworkShareOutcomeStorageOffline: return sidecarText("unsent_error_holder_offline")
        case SdkSidecarNetworkShareOutcomeNoRoom: return sidecarText("netshare_look_no_room")
        case SdkSidecarNetworkShareOutcomeTooLarge: return sidecarText("netshare_look_too_large")
        case SdkSidecarNetworkShareOutcomeNoCode: return sidecarText("netshare_no_code")
        case SdkSidecarNetworkShareOutcomeOffline: return sidecarText("netshare_offline")
        case SdkSidecarNetworkShareOutcomeUnsure: return sidecarText("netshare_notice_unsure")
        default: return sidecarText("storage_act_refused")
        }
    }
}
