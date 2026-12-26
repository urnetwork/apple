//
//  BotRemoteSession.swift
//  URnetwork
//
//  A session that a harness on another device or in an enclave has open
//  (DESIGN-UI T9, T2): what names it, how a page opens it, and what is said of
//  the link to it.
//

import SwiftUI
import URnetworkSdk

/// Opened by its row (T9's Join), by its agent (T2), or by the card of its
/// run. One of `agentId` and `runId` can be "".
struct BotRemoteSession: Hashable {
    /// as the sdk names a harness
    let harnessId: String
    var agentId = ""
    var runId = ""
    /// the device's or the enclave's, "" where nobody knows it
    var holderName = ""
    var label = ""

    var name: String { BotSessionWords.name(label, key: runId.isEmpty ? agentId : runId) }

    var holder: String {
        holderName.isEmpty ? BotSessionWords.unnamed(isHere: false) : sidecarName(holderName)
    }
}

extension BotSessionsScreen.Session {
    var remote: BotRemoteSession {
        BotRemoteSession(
            harnessId: harnessId, agentId: harnessAgentId, runId: id, holderName: holderName, label: label
        )
    }
}

private struct BotOpenRemoteKey: EnvironmentKey {
    static let defaultValue: (BotRemoteSession) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Opens the page of a session that another harness has open, over the
    /// page it is asked from.
    var botOpenRemote: (BotRemoteSession) -> Void {
        get { self[BotOpenRemoteKey.self] }
        set { self[BotOpenRemoteKey.self] = newValue }
    }
}

enum BotRemoteWords {
    /// What helps where a session isn't followed.
    enum Help {
        case retry
        case credit
        /// only Support can say more
        case support
    }

    /// Why the session isn't followed; nil for a reason that this build has no
    /// words for, which claims nothing of the other device.
    static func link(_ errorId: String, holder: String) -> String? {
        switch errorId {
        case SdkSidecarThreadLinkOlder: return sidecarText("sidecar_thread_link_older", holder)
        case SdkSidecarThreadLinkNotAnswering: return sidecarText("sidecar_thread_link_not_answering", holder)
        case SdkSidecarThreadLinkStopped: return sidecarText("sidecar_thread_link_stopped", holder)
        case SdkSidecarThreadLinkStoppedCredit: return sidecarText("sidecar_thread_link_stopped_credit", holder)
        case SdkSidecarThreadLinkStoppedHold: return sidecarText("compute_hold")
        case SdkSidecarThreadLinkSessionEnded: return sidecarText("sidecar_thread_link_ended", holder)
        case SdkSidecarThreadLinkDenied, SdkSidecarReadNotAllowed:
            return sidecarText("sidecar_thread_link_denied", holder)
        default: return BotHarnessWords.denied(errorId)
        }
    }

    static func help(_ errorId: String) -> Help? {
        switch errorId {
        case SdkSidecarThreadLinkStoppedCredit: return .credit
        case SdkSidecarThreadLinkStoppedHold: return .support
        case SdkSidecarThreadLinkSessionEnded, SdkSidecarThreadLinkDenied, SdkSidecarReadNotAllowed: return nil
        default:
            // a setting of the network, or what this computer can't do, is the
            // same when it is asked again
            return BotHarnessWords.denied(errorId) == nil ? .retry : nil
        }
    }

    /// Under the rows, why nothing more comes to them. Where there are none
    /// the page says it in their place.
    static func followed(_ screen: BotThreadScreen, holder: String) -> String? {
        guard screen.shown.body == .content || screen.shown.body == .empty else { return nil }
        if let words = link(screen.linkErrorId, holder: holder) {
            return words
        }
        return screen.isEnded || !screen.linkErrorId.isEmpty ? sidecarText("bot_agents_live_unavailable") : nil
    }

    /// What didn't reach the agent, or may not have. An answer's stands on its
    /// card.
    static func failed(_ screen: BotThreadScreen) -> String? {
        switch screen.told.failedActId {
        case SdkSidecarThreadToldSay:
            return screen.told.failedId == SdkSidecarThreadTellUnsure
                ? sidecarText("bot_agents_send_unsure") : sidecarText("bot_run_send_failed")
        case SdkSidecarThreadToldStop where screen.isRunning:
            // an agent that is no longer at work has nothing to stop
            return sidecarText("bot_session_stop_unsure")
        default: return nil
        }
    }

    /// How a text goes: a busy agent that takes more than prompts reads it
    /// once it has no more work.
    static func howId(_ screen: BotThreadScreen) -> String {
        screen.isRunning && screen.can.steer ? SdkSidecarThreadSayFollowUp : SdkSidecarThreadSayPrompt
    }

    /// A dialog as T22's card has it, with `text` typed in it. A notice, a
    /// connection and a delivery's review are answered on their own device, and
    /// so is one whose answer was sent and may have arrived: an answer goes
    /// once.
    static func request(
        _ row: BotThreadRow, _ asked: BotThreadRequest, in screen: BotThreadScreen, text: String
    ) -> BotRequestsScreen.Request {
        let told = screen.told
        let failedId = told.failedActId == SdkSidecarThreadToldAnswer && told.requestId == asked.requestId
            ? told.failedId : ""
        let isAnswered = [SdkSidecarRunRequestSelect, SdkSidecarRunRequestConfirm, SdkSidecarRunRequestInput]
            .contains(asked.kindId) && !asked.isDeliveryReview
        let isOffered = isAnswered && screen.can.answer && (failedId.isEmpty || failedId == SdkSidecarThreadTellNotSent)
        let isBlank = BotFold.trimmed(text).isEmpty
        // the one question of the harness's own that comes from another device:
        // a card for any other needs facts that the thread doesn't have
        let isFailure = asked.purposeId == SdkSidecarRunPurposeModelFailure
        let choiceIds = isFailure && asked.choiceIds.count == asked.options.count
            ? asked.choiceIds : asked.options.map { _ in "" }
        // the page of the tiers is accepted on any device, and the run goes on
        // where it is
        let isTiers = asked.kindId == SdkSidecarRunRequestModelTiers
        return BotRequestsScreen.Request(
            id: asked.requestId, version: row.version, kindId: isOffered || isTiers ? asked.kindId : "",
            purposeId: isFailure ? asked.purposeId : "",
            isUntrusted: row.isUntrusted, title: asked.title, message: asked.message,
            options: zip(asked.options, choiceIds).map { .init(option: $0, label: $0, choiceId: $1, price: nil) },
            placeholder: asked.placeholder, text: text, plan: "", resetAt: nil, review: nil, canAlwaysWait: false,
            isAlwaysWait: false, hasAlwaysWaitFailed: false, disclosure: nil, disclosureShown: .loading,
            canAnswer: isOffered && (asked.kindId != SdkSidecarRunRequestInput || !isBlank), canCancel: isOffered,
            // the sdk takes one answer at a time
            isSending: !told.answeringId.isEmpty,
            failedReasonId: isOffered && !failedId.isEmpty ? SdkSidecarRunRequestFailed : "",
            maybeCharged: asked.maybeCharged
        )
    }
}
