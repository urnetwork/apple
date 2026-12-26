//
//  BotAgentWords.swift
//  URnetwork
//
//  The words of an agent's states and of the feed's items (DESIGN-UI T5, T6,
//  T8).
//

import Foundation
import URnetworkSdk

enum BotAgentWords {
    static func state(_ stateId: String, isRetired: Bool = false, isStopped: Bool = false) -> String {
        if isRetired {
            return sidecarText("bot_agent_retired")
        }
        if isStopped {
            return sidecarText("bot_run_stopped")
        }
        switch stateId {
        case SdkSidecarAgentStateWorking: return sidecarText("bot_agent_status_working")
        case SdkSidecarAgentStateWaiting: return sidecarText("bot_agent_status_waiting")
        case SdkSidecarAgentStateIdle: return sidecarText("bot_agent_status_idle")
        case SdkSidecarAgentStateBlocked: return sidecarText("bot_agent_status_blocked")
        case SdkSidecarAgentStateOffline: return sidecarText("bot_agent_status_offline")
        default: return sidecarText("bot_agent_status_unknown")
        }
    }

    /// The mark beside the word, never alone. One that was stopped has an idle
    /// one's.
    static func dot(_ stateId: String, isRetired: Bool = false, isStopped: Bool = false) -> KitDot {
        if isRetired || isStopped {
            return .idle
        }
        switch stateId {
        case SdkSidecarAgentStateWorking: return .working
        case SdkSidecarAgentStateWaiting: return .waiting
        case SdkSidecarAgentStateBlocked: return .caution
        case SdkSidecarAgentStateOffline: return .offline
        default: return .idle
        }
    }

    static func state(of agent: BotFeedScreen.Agent) -> String {
        state(agent.stateId, isRetired: agent.isRetired, isStopped: agent.isStopped)
    }

    static func dot(of agent: BotFeedScreen.Agent) -> KitDot {
        dot(agent.stateId, isRetired: agent.isRetired, isStopped: agent.isStopped)
    }

    // MARK: its end

    /// What came of the end, "" for nothing yet. One that this app doesn't know
    /// is no word that it has ended.
    static func ended(_ outcomeId: String, name: String) -> String? {
        switch outcomeId {
        case SdkSidecarAgentEndNone: return nil
        case SdkSidecarAgentEndDone: return sidecarText("bot_agent_end_done", sidecarName(name))
        case SdkSidecarAgentEndNotHere: return sidecarText("bot_agent_end_not_here", sidecarName(name))
        case SdkSidecarAgentEndFailed: return sidecarText("bot_agent_end_failed", sidecarName(name))
        default: return sidecarText("bot_agent_end_unsure", sidecarName(name))
        }
    }

    // MARK: the feed

    static func sender(_ agentName: String, isPerson: Bool) -> String {
        isPerson ? sidecarText("bot_agents_you") : agentName
    }

    static func message(_ text: String, isWithheld: Bool) -> String {
        isWithheld ? sidecarText("bot_agents_message_withheld") : text
    }

    static func unverified(_ isVerified: Bool) -> String? {
        isVerified ? nil : sidecarText("bot_agents_unverified")
    }

    /// An item's facts, then its words, then the newest reply to it.
    static func item(_ item: BotFeedScreen.Item) -> String? {
        let facts: String?
        switch item.kindId {
        case SdkSidecarFeedKindStatus:
            facts = KitRules.facts([state(item.stateId), item.hostName, unverified(item.isVerified)])
        case SdkSidecarFeedKindSummary:
            facts = KitRules.facts([sidecarText("bot_agents_summary_tag"), item.hostName, unverified(item.isVerified)])
        case SdkSidecarFeedKindLaunch:
            facts = KitRules.facts([
                sidecarText("bot_agents_started_by", sidecarName(item.parentName)), item.hostName,
                unverified(item.isVerified),
            ])
        default:
            facts = thread(item)
        }
        return BotLines.joined([
            facts,
            message(item.text, isWithheld: item.isWithheld),
            item.replies.last.map {
                sender($0.agentName, isPerson: $0.isPerson) + ": " + message($0.text, isWithheld: $0.isWithheld)
            },
            item.replyCount <= 1 ? nil : sidecarText("bot_agents_more_replies", item.replyCount - 1),
        ])
    }

    /// Whom a thread is to, and what to know of it.
    static func thread(_ item: BotFeedScreen.Item) -> String? {
        let to: String
        if !item.toNames.isEmpty {
            to = names(item.toNames)
        } else {
            to = item.isPerson ? sidecarText("bot_agents_all_agents") : sidecarText("bot_agents_you")
        }
        return KitRules.facts([
            sidecarText("bot_agents_goes_to", to),
            item.isClosed ? sidecarText("bot_agents_closed") : nil,
            unverified(item.isVerified),
        ])
    }

    private static func names(_ names: [String]) -> String {
        names.map(sidecarName).joined(separator: ", ")
    }

    // MARK: the message to them

    static func recipients(_ composer: BotFeedScreen.Composer) -> String {
        switch composer.toId {
        case SdkSidecarFeedToAll:
            return sidecarText("bot_agents_goes_to", sidecarText("bot_agents_all_agents"))
        case SdkSidecarFeedToNamed:
            return sidecarText("bot_agents_goes_to", names(composer.names))
        case SdkSidecarFeedToOffline:
            return KitRules.facts([names(composer.names), sidecarText("bot_agent_status_offline")]) ?? ""
        default:
            return sidecarText("bot_agents_to_unknown", names(composer.names.map { "@" + $0 }))
        }
    }

    /// What came of the last message where it did not simply go.
    static func outcome(_ composer: BotFeedScreen.Composer) -> String? {
        switch composer.outcomeId {
        case SdkSidecarFeedSendNone: return nil
        case SdkSidecarFeedSendUnsure: return sidecarText("bot_agents_send_unsure")
        default:
            return composer.outcomeNames.isEmpty
                ? sidecarText("bot_agents_not_sent")
                : sidecarText("bot_agents_not_sent_to", names(composer.outcomeNames))
        }
    }
}
