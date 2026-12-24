//
//  BotQuestionCard.swift
//  URnetwork
//
//  One question of a run (DESIGN-UI T32): it waits with its answers, or says
//  what it came to. An answer is chosen by its words, so none is cut.
//

import SwiftUI
import URnetworkSdk

struct BotQuestionCard: View {
    let question: BotQuestionsScreen.Question
    let controller: BotQuestionsController?

    var body: some View {
        if question.isOpen {
            KitPinned(request: AnyHashable(question.asked)) {
                if question.isTainted {
                    KitNote(text: sidecarText("bot_run_untrusted_text"))
                }
                BotQuestionParts(
                    parts: question.parts,
                    isEnabled: !question.isSending && controller != nil,
                    onChoose: { part, option, isChosen in
                        controller?.choose(question.id, part: part, option: option, isChosen: isChosen)
                    },
                    onOther: { part, text in controller?.setOther(question.id, part: part, text: text) }
                )
                if let facts {
                    KitNote(text: facts)
                }
            } acts: {
                BotNotTaken(reasonId: question.failedReasonId)
                KitActions(actions: actions, menuLabel: String(localized: "Send"))
            }
        } else {
            KitGroup {
                KitRow(
                    title: question.parts.first?.question ?? "",
                    supporting: KitRules.facts([outcome, question.why] + question.answers),
                    isWhole: true
                )
            }
        }
    }

    private var facts: String? {
        KitRules.facts([
            question.isWorking ? sidecarText("plan_work_continues") : nil,
            question.deadlineAt.map { sidecarText("bot_question_answer_by", BotRunWords.clock($0)) },
        ])
    }

    private var actions: [KitAction] {
        var actions: [KitAction] = []
        if !question.isOneTap || question.canSend {
            actions.append(KitAction(
                label: String(localized: "Send"), isEnabled: question.canSend && !question.isSending
            ) { controller?.send(question.id) })
        }
        if question.canSendRecommended {
            actions.append(KitAction(
                label: sidecarText("plan_use_recommendation"), isEnabled: !question.isSending, needsAll: true
            ) { controller?.sendRecommended(question.id) })
        }
        return actions
    }

    private var outcome: String {
        switch question.stateId {
        case SdkSidecarRunQuestionDecided: return sidecarText("plan_decided")
        case SdkSidecarRunQuestionWithdrawn: return sidecarText("plan_withdrawn")
        case SdkSidecarRunQuestionAnswered: return sidecarText("bot_run_request_answered")
        default: return sidecarText("plan_unanswered")
        }
    }
}

/// What a question has to choose from (T32, and one left open in T35): each
/// part with its suggested answers, and under them the person's own words.
/// What is chosen is the controller's.
struct BotQuestionParts: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let parts: [BotQuestionPart]
    let isEnabled: Bool
    let onChoose: (_ part: Int, _ option: Int, _ isChosen: Bool) -> Void
    let onOther: (_ part: Int, _ text: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    if !part.header.isEmpty {
                        Text(verbatim: part.header)
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    Text(verbatim: part.question)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .accessibilityAddTraits(.isHeader)
                }
                if !part.options.isEmpty {
                    options(part, index: index)
                }
                BotAnswerField(
                    label: part.options.isEmpty ? sidecarText("bot_thr_reply") : sidecarText("plan_other"),
                    held: part.other,
                    isEnabled: isEnabled
                ) { onOther(index, $0) }
            }
        }
    }

    private func options(_ part: BotQuestionPart, index: Int) -> some View {
        KitGroup {
            ForEach(Array(part.options.enumerated()), id: \.offset) { _, option in
                KitRow(
                    title: option.label,
                    supporting: KitRules.facts([
                        option.isRecommended ? sidecarText("plan_recommended") : nil, option.about,
                    ]),
                    end: .choice(isChosen: option.isChosen),
                    isEnabled: isEnabled,
                    isWhole: true
                ) { onChoose(index, option.option, !(option.isChosen && part.isMultiple)) }
                    // what "Use the recommended answer" sends is read to here
                    .kitAsked(option.isRecommended && option.preview.isEmpty)
                if !option.preview.isEmpty {
                    KitCode(text: option.preview)
                        .padding(.horizontal, KitSpace.edge)
                        .padding(.bottom, KitSpace.m)
                        .kitAsked(option.isRecommended)
                }
            }
        }
    }
}

/// An answer or a change that was not taken, and why. Nothing for "".
struct BotNotTaken: View {
    let reasonId: String

    var body: some View {
        if !reasonId.isEmpty {
            let words = BotRunWords.notTaken(reasonId)
            KitNote(text: words)
                .onAppear { KitAnnouncement.say(words) }
        }
    }
}
