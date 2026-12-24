//
//  BotRunQuestionsController.swift
//  URnetwork
//
//  What a run asked the person (DESIGN-UI T32) over the sdk's
//  SidecarRunQuestionsViewController: the ones that wait among the ones that
//  are settled.
//

import Foundation
import URnetworkSdk

struct BotQuestionsScreen: SidecarScreenValue {
    struct Question: Identifiable {
        let id: String
        let version: Int64
        /// an SdkSidecarRunQuestion* state
        let stateId: String
        /// it read outside content before it asked
        let isTainted: Bool
        /// the agent goes on meanwhile with what the answer doesn't change
        let isWorking: Bool
        let deadlineAt: Date?
        let parts: [BotQuestionPart]
        /// choosing sends it
        let isOneTap: Bool
        let canSend: Bool
        let canSendRecommended: Bool
        let failedReasonId: String
        /// what it came to, a line for each part
        let answers: [String]
        /// of one withdrawn
        let why: String

        /// It is still the person's to answer, or their answer is on its way.
        var isOpen: Bool { stateId == SdkSidecarRunQuestionWaiting || isSending }
        var isSending: Bool { stateId == SdkSidecarRunQuestionSending }

        /// All that it asks: another question as this changes. What the person
        /// chose or wrote so far is not of it.
        var asked: [String] {
            var asked = [id]
            for part in parts {
                asked += [part.header, part.question]
                for option in part.options {
                    asked += [option.label, option.about, option.preview, option.isRecommended ? "recommended" : ""]
                }
            }
            return asked
        }
    }

    var version: Int64 = 0
    var agentId = ""
    var questions: [Question] = []
}

/// One thing a run asks. An agent's words, but `other`, the person's own.
struct BotQuestionPart {
    /// `option` names it to the controller
    struct Option {
        let option: Int
        let label: String
        let about: String
        let preview: String
        let isRecommended: Bool
        let isChosen: Bool
    }

    let header: String
    let question: String
    /// more than one can be chosen
    let isMultiple: Bool
    let options: [Option]
    let other: String

    static func parts(_ list: SdkSidecarRunQuestionPartList?) -> [BotQuestionPart] {
        sidecarValues(list?.len(), { list?.get($0) }, BotQuestionPart.init)
    }
}

private extension BotQuestionPart {
    init(_ part: SdkSidecarRunQuestionPart) {
        header = part.header
        question = part.question
        isMultiple = part.multiple
        options = sidecarValues(part.options?.len(), { part.options?.get($0) }, Option.init)
        other = part.other
    }
}

private extension BotQuestionPart.Option {
    init(_ option: SdkSidecarRunQuestionOption) {
        self.option = option.option
        label = option.label
        about = option.description
        preview = option.preview
        isRecommended = option.recommended
        isChosen = option.chosen
    }
}

final class BotQuestionsController: SidecarScreenController {
    private let questions: SdkSidecarRunQuestionsViewController

    init?(_ source: SidecarSource) {
        guard let questions = source.sidecar.openRunQuestionsViewController(source.api) else { return nil }
        self.questions = questions
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = questions.add(BotQuestionsChanges(changed))
        return { sub?.close() }
    }

    func start() { questions.start() }
    func stop() { questions.stop() }
    func close() { questions.close() }

    func read(after held: BotQuestionsScreen?) -> BotQuestionsScreen? {
        guard let snapshot = questions.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotQuestionsScreen(
            version: snapshot.version,
            agentId: snapshot.agentId,
            questions: sidecarValues(snapshot.questions?.len(), { snapshot.questions?.get($0) }) { question in
                held?.questions.first { $0.id == question.key && $0.version == question.version } ?? .init(question)
            }
        )
    }

    // MARK: what the person does. Each returns at once

    func setAgent(_ agentId: String) { questions.setAgent(agentId) }
    func retry() { questions.retry() }
    func choose(_ key: String, part: Int, option: Int, isChosen: Bool) {
        questions.choose(key, part: part, option: option, chosen: isChosen)
    }
    /// The person's own words, chosen while there are any.
    func setOther(_ key: String, part: Int, text: String) {
        questions.setOther(key, part: part, chosen: !text.isEmpty, text: text)
    }
    func send(_ key: String) { questions.send(key) }
    func sendRecommended(_ key: String) { questions.sendRecommended(key) }
}

/// The controller's listener, on an sdk thread.
private final class BotQuestionsChanges: NSObject, SdkSidecarRunQuestionsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func runQuestionsChanged() {
        changed()
    }
}

private extension BotQuestionsScreen.Question {
    init(_ question: SdkSidecarRunQuestion) {
        id = question.key
        version = question.version
        stateId = question.state
        isTainted = question.tainted
        isWorking = question.working
        deadlineAt = sidecarDate(millis: question.deadlineMillis)
        parts = BotQuestionPart.parts(question.parts)
        isOneTap = question.oneTap
        canSend = question.canSend
        canSendRecommended = question.canSendRecommended
        failedReasonId = question.failedReason
        answers = sidecarValues(question.answers?.len(), { question.answers?.get($0) }) { answer in
            ((answer.labels.map(sidecarStrings) ?? []) + [answer.other]).filter { !$0.isEmpty }.joined(separator: ", ")
        }.filter { !$0.isEmpty }
        why = question.why
    }
}
