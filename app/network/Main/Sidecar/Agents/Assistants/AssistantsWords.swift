//
//  AssistantsWords.swift
//  URnetwork
//
//  What the ids of the outside assistants say. An assistant's name and the
//  site that its sign-in returns to are its own words: text, never a link.
//

import Foundation
import URnetworkSdk

enum AssistantsWords {
    typealias Approval = AssistantsScreen.Approval

    /// A Mac's app serves them by itself (owner decision 1648): what is said of
    /// this computer is the app's, and an `ur` on the same Mac is in the list of
    /// the others. A phone serves none.
    #if os(macOS)
    static let isInApp = true
    #else
    static let isInApp = false
    #endif

    /// How it stands on this computer, "" for a state that this version
    /// doesn't know.
    static func here(_ here: AssistantsScreen.Here, isInApp: Bool = false) -> String {
        switch here.stateId {
        case SdkSidecarAssistantsCantServe: return refusal(here.refusalId)
        case SdkSidecarAssistantsOff:
            return isInApp ? sidecarText("assistants_off_app") : sidecarText("assistants_off")
        case SdkSidecarAssistantsConnecting: return sidecarText("assistants_connecting")
        case SdkSidecarAssistantsOn: return sidecarText("assistants_on")
        case SdkSidecarAssistantsTaking:
            return sidecarText(
                "assistants_taking", here.windowEndsAt?.formatted(date: .omitted, time: .shortened) ?? ""
            )
        case SdkSidecarAssistantsUnread: return sidecarText("assistants_unread")
        case SdkSidecarAssistantsAsked: return sidecarText("assistants_cloud_asked")
        default: return ""
        }
    }

    /// Why this device doesn't serve them.
    static func refusal(_ id: String) -> String {
        switch id {
        case SdkSidecarAssistantsRefusedPhone: return sidecarText("assistants_refused_phone")
        case SdkSidecarAssistantsRefusedPage: return sidecarText("assistants_refused_page")
        case SdkSidecarAssistantsRefusedEnclave: return sidecarText("assistants_refused_enclave")
        case SdkSidecarAssistantsRefusedNetwork: return sidecarText("assistants_refused_network")
        case SdkSidecarAssistantsRefusedApp: return sidecarText("assistants_refused_app")
        case SdkSidecarAssistantsRefusedNoInternet: return sidecarText("assistants_refused_no_internet")
        case SdkSidecarAssistantsRefusedUnreachable: return sidecarText("assistants_refused_unreachable")
        default: return sidecarText("assistants_refused_device")
        }
    }

    /// When an address is reached: a Mac's app serves by itself, and only while
    /// it runs.
    static func awake(isInApp: Bool) -> String {
        isInApp ? sidecarText("assistants_awake_app") : sidecarText("assistants_awake")
    }

    static func computer(_ name: String) -> String {
        name.isEmpty ? String(localized: "Unknown device") : sidecarName(name)
    }

    /// Under its name in the list: through which computer and until when, and
    /// what came of a removal that left it.
    static func facts(_ assistant: Approval) -> String? {
        KitRules.facts([
            through(assistant), until(assistant),
            assistant.outcomeId.isEmpty ? nil : LastingApprovalsWords.outcome(assistant.outcomeId, of: assistant),
        ])
    }

    static func through(_ assistant: Approval) -> String {
        sidecarText("assistants_through", computer(assistant.deviceName))
    }

    static func until(_ assistant: Approval) -> String? {
        assistant.expiresAt.map { sidecarText("assistants_until", $0.formatted(date: .abbreviated, time: .omitted)) }
    }

    /// Where its sign-in returned to, what it reads and whether it may also
    /// change things. Nothing for what is no assistant.
    static func access(_ approval: Approval) -> [KitFact] {
        guard let use = approval.assistant else { return [] }
        let reads = [
            use.readsFiles ? "approval_word_assistant_files" : nil,
            use.readsMail ? "approval_word_assistant_mail" : nil,
            use.readsSessions ? "approval_word_assistant_sessions" : nil,
            use.readsNetwork ? "approval_word_assistant_network" : nil,
        ].compactMap { $0 }.map { sidecarText($0) }
        return [
            KitFact(label: sidecarText("approval_field_assistant_site"), value: sidecarAddress(use.site)),
            KitFact(label: sidecarText("approval_field_assistant_reads"), value: reads.joined(separator: "\n")),
            KitFact(
                label: sidecarText("approval_field_assistant_changes"),
                value: sidecarText(
                    use.mayChange ? "approval_word_assistant_also_changes" : "approval_word_assistant_reads_only"
                )
            ),
        ].filter { !$0.value.isEmpty }
    }

    /// What is asked first, and the button that does it. Nil for a question
    /// that this version doesn't know.
    static func question(_ review: AssistantsScreen.Review) -> (title: String, body: String, button: String)? {
        switch review.actId {
        case SdkSidecarAssistantsActTurnOn:
            if let cloud = review.cloud {
                guard let warning = warning(review.warningId) else { return nil }
                return (
                    sidecarText("assistants_cloud_turn_on_ask", computer(cloud.name)),
                    [sidecarText("assistants_cloud_turn_on_body"), warning].filter { !$0.isEmpty }
                        .joined(separator: "\n\n"),
                    sidecarText("assistants_turn_on")
                )
            }
            return (
                sidecarText("assistants_turn_on_ask"), sidecarText("assistants_turn_on_body"),
                sidecarText("assistants_turn_on")
            )
        case SdkSidecarAssistantsActTurnOff:
            return (
                sidecarText("assistants_turn_off_ask"),
                review.assistantCount == 0
                    ? review.cloud == nil && isInApp
                        ? sidecarText("assistants_turn_off_none_app") : sidecarText("assistants_turn_off_none")
                    : sidecarText("assistants_turn_off_body", Int(review.assistantCount)),
                sidecarText("assistants_turn_off")
            )
        case SdkSidecarAssistantsActRemove:
            return (
                sidecarText("assistants_remove_ask", sidecarName(review.assistant?.name ?? "")),
                sidecarText("assistants_remove_body"), sidecarText("assistants_remove")
            )
        default:
            return nil
        }
    }

    /// What stands with the question, "" for nothing. Nil for a warning that this
    /// version has no words for: nobody says yes past it.
    private static func warning(_ id: String) -> String? {
        switch id {
        case "": return ""
        case SdkSidecarAssistantsWarningCathedral: return sidecarText("assistants_cloud_cathedral")
        default: return nil
        }
    }

    /// Under the name of the cloud computer that it is about.
    static func notice(_ notice: AssistantsScreen.Notice) -> String {
        [notice.cloud.map { computer($0.name) }, outcome(notice)].compactMap { $0 }.joined(separator: "\n")
    }

    private static func outcome(_ notice: AssistantsScreen.Notice) -> String {
        switch notice.id {
        case SdkSidecarAssistantsNoticeAsked: return sidecarText("assistants_cloud_asked")
        case SdkSidecarAssistantsNoticeTurnedOff: return sidecarText("assistants_turned_off")
        case SdkSidecarAssistantsNoticeNotKept: return sidecarText("assistants_not_kept")
        case SdkSidecarAssistantsNoticeUnanswered: return sidecarText("assistants_unanswered")
        case SdkSidecarAssistantsNoticeRemove:
            let isGone = [SdkSidecarStandingOutcomeDone, SdkSidecarStandingOutcomeGone].contains(notice.outcomeId)
            return [
                notice.assistant.map { sidecarName($0.name) },
                isGone
                    ? sidecarText("assistants_removed")
                    : LastingApprovalsWords.outcome(notice.outcomeId, of: notice.assistant),
            ].compactMap { $0 }.joined(separator: "\n")
        default: return sidecarText("assistants_refused")
        }
    }
}
