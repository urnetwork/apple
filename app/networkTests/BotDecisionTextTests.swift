//
//  BotDecisionTextTests.swift
//  networkTests
//

#if os(iOS)
import SwiftUI
import Testing
import UIKit
import URnetworkSdk
@testable import URnetwork

/**
 * Text that a person decides by wraps and is never cut (DESIGN-UI T22, T23,
 * T32, T33, T70): with a long one each card is as much taller as its lines.
 */
@MainActor
struct BotDecisionTextTests {

    private static let width: CGFloat = 320
    /// about twelve lines of a phone
    private static let long = Array(repeating: "Keep the shipped behavior for a member who left.", count: 9)
        .joined(separator: " ")

    private func height(_ view: some View) -> CGFloat {
        let host = UIHostingController(
            rootView: view
                .frame(width: Self.width)
                .fixedSize(horizontal: false, vertical: true)
                .environmentObject(ThemeManager.shared)
        )
        return host.sizeThatFits(in: CGSize(width: Self.width, height: .greatestFiniteMagnitude)).height
    }

    /// The long one is at least eight lines taller than the short one.
    private func expectWhole(_ view: (String) -> some View, sourceLocation: SourceLocation = #_sourceLocation) {
        let lineHeight = UIFont.preferredFont(forTextStyle: .footnote).lineHeight
        #expect(8 * lineHeight < height(view(Self.long)) - height(view("Keep")), sourceLocation: sourceLocation)
    }

    private func request(_ kindId: String, option: String = "Keep", message: String = "") -> BotRequestsScreen.Request {
        .init(
            id: "request", version: 1, kindId: kindId, purposeId: "", isUntrusted: false, title: "Which one?",
            message: message, options: [.init(option: option, label: option, choiceId: "", price: nil)], placeholder: "", text: "",
            plan: "", resetAt: nil, review: nil, canAlwaysWait: false, isAlwaysWait: false, hasAlwaysWaitFailed: false,
            disclosure: nil, disclosureShown: .loading, canAnswer: true, canCancel: true, isSending: false,
            failedReasonId: ""
        )
    }

    @Test func anAnswerToChoose() {
        expectWhole { text in
            BotRequestCard(request: request(SdkSidecarRunRequestSelect, option: text), controller: nil, onDisclosure: {})
        }
    }

    @Test func whatIsAsked() {
        expectWhole { text in
            BotRequestCard(request: request(SdkSidecarRunRequestConfirm, message: text), controller: nil, onDisclosure: {})
        }
    }

    /// Retry can cost a second time, so the question says it.
    @Test func whatMayCostASecondTime() {
        func height(_ maybeCharged: Bool) -> CGFloat {
            var asked = request(SdkSidecarRunRequestSelect, option: "Retry")
            asked.maybeCharged = maybeCharged
            return self.height(BotRequestCard(request: asked, controller: nil, onDisclosure: {}))
        }
        let lineHeight = UIFont.preferredFont(forTextStyle: .footnote).lineHeight
        #expect(height(false) + 2 * lineHeight < height(true))
    }

    @Test func aQuestionsOption() {
        expectWhole { text in
            BotQuestionParts(
                parts: [.init(
                    header: "", question: "Which one?", isMultiple: false,
                    options: [.init(option: 0, label: text, about: "", preview: "", isRecommended: false, isChosen: false)],
                    other: ""
                )],
                isEnabled: true, onChoose: { _, _, _ in }, onOther: { _, _ in }
            )
        }
    }

    @Test func aFindingAndItsCriterion() {
        expectWhole { BotFindings(reasons: [.init(criterion: "Tests", finding: $0, evidence: "")]) }
        expectWhole { BotFindings(reasons: [.init(criterion: $0, finding: "It fails", evidence: "")]) }
    }

    @Test func whatIsApproved() {
        expectWhole { BotApprovalCard(approval: self.approval(text: $0), controller: nil) }
        expectWhole { BotApprovalCard(approval: self.approval(content: $0), controller: nil) }
    }

    @Test func whatAnotherDeviceDecides() {
        let content = { (text: String) in
            ApprovalLine(
                id: "command", name: "command", values: [.init(id: "", kindId: "content", text: text, number: 0)],
                text: text, isOutside: false, entryNumber: 0, before: "", isChange: false
            )
        }
        expectWhole { BotApprovalElsewhere(approval: self.elsewhere(.asked(text: $0, lines: []))) }
        expectWhole { BotApprovalElsewhere(approval: self.elsewhere(.asked(text: "", lines: [content($0)]))) }
    }

    private func elsewhere(_ request: PendingApproval) -> BotThreadApproval {
        .init(
            approvalId: "one", request: request, isShortened: false, isTainted: false, stateId: "",
            isAutomatic: false, note: "", isParked: false, isChanged: false
        )
    }

    /// A request by its whole text, as an older core sends it, or by its lines.
    private func approval(text: String = "", content: String = "") -> BotApprovalsScreen.Approval {
        let line = ApprovalLine(
            id: "content", name: "content", values: [.init(id: "", kindId: "content", text: content, number: 0)],
            text: content, isOutside: true, entryNumber: 0, before: "", isChange: false
        )
        return .init(
            id: "one", version: 1, agentId: "agent", runId: "run",
            request: .asked(text: text, lines: content.isEmpty ? [] : [line]),
            isTainted: false, isDeciding: false, outcomeId: "", outcomeText: ""
        )
    }

    // MARK: runs in other harnesses (T20, T21)

    private func attached(prompt: String) -> BotAttachedScreen.Run {
        .init(
            id: "run", version: 1, deviceName: "dana-laptop", session: "session", project: "sidecar",
            harness: "Claude Code", model: "", effort: "", task: "Fix the test", sentAt: nil,
            stateId: SdkSidecarAttachedWaiting, position: 0, isAway: false, startsAfterTurn: false, reason: "",
            tool: "", lastWords: "", result: "", stopReason: "",
            prompt: .init(
                id: "prompt", text: prompt, deviceName: "dana-laptop",
                stateId: SdkSidecarAttachedPromptAnswer, canAnswer: true
            ),
            canStop: true, canSteer: false, switchId: "", sendingId: "", failedId: "", unsentText: ""
        )
    }

    @Test func aHarnesssPrompt() {
        expectWhole { BotAttachedAsk(run: attached(prompt: $0), controller: nil) }
    }

    @Test func whatASessionMayDoWithoutAsking() {
        expectWhole { text in
            BotAttachedSessionRow(
                session: .init(
                    id: "session", deviceName: "dana-laptop", project: "sidecar", session: "", harness: "Claude Code",
                    model: "", effort: "", permission: text, isBusy: false
                ),
                onChoose: nil
            )
        }
    }

    // MARK: what a remote harness exposes (T3)

    @Test func whatAMachinesHolderCouldRead() {
        let terms = ComputePlansScreen.Terms(
            name: "work", shape: "cpu-1", provider: "akash", providerName: "Akash", label: "", regionClaim: "",
            hourNanoUsd: 1, isReserved: false, reserveNanoUsd: 0, isIndexer: false
        )
        let disclosures: [(String) -> ComputePlansScreen.Disclosure] = [
            { .init(id: "one", version: 1, label: "", asks: $0, summary: "", exposed: [], privateLines: []) },
            { .init(id: "one", version: 1, label: "", asks: "", summary: "", exposed: [$0], privateLines: []) },
            { .init(id: "one", version: 1, label: "", asks: "", summary: "", exposed: [], privateLines: [$0]) },
        ]
        for disclosure in disclosures {
            expectWhole { text in
                VStack(spacing: 0) {
                    ComputeEnclaveReview(terms: terms, disclosure: disclosure(text), controller: nil)
                }
            }
        }
    }

    // MARK: what is lost (T37), what goes with a value (T42), and how a call leaves (T24)

    @Test func whatADropTakesAway() {
        expectWhole { text in
            BotLeftOpenEffectRow(effect: .init(
                id: "one", version: 1, kindId: SdkSidecarLeftOpenEffectIgnoredFile, text: text, about: "", preview: "",
                byteCount: 10, changeId: "", isDeleted: false, step: nil, loss: nil
            ))
        }
    }

    @Test func whatIsAskedInPrivate() {
        expectWhole { text in
            var request = HumanInputScreen()
            request.canSubmit = true
            request.call = text
            return HumanInputForm(request: request, controller: nil)
        }
        expectWhole { text in
            var request = HumanInputScreen()
            request.canSubmit = true
            request.destination = text
            return HumanInputForm(request: request, controller: nil)
        }
    }

    @Test func whyAWayCannotBeChosen() {
        expectWhole { text in
            ModelExitsWayRow(
                way: .init(
                    id: "way", kindId: SdkSidecarModelExitDevice, target: "", isChosen: false, isAway: false,
                    canChoose: false, refusedId: "other", refusal: text
                ),
                isOwn: true, onChoose: nil
            )
        }
    }

    // MARK: what a program, a template or a skill asks (T15 to T18, T51, T55 to T58)

    private func disclosure(asks: String = "", summary: String = "", exposed: String = "") -> DisclosureText {
        let text = SdkSidecarDisclosureText()
        text.asksText = asks
        text.summary = summary
        let lines = SdkStringList()
        lines?.add(exposed)
        text.exposed = lines
        return DisclosureText(text)
    }

    @Test func whatAReviewAsksToAccept() {
        let disclosures = [{ self.disclosure(asks: $0) }, { self.disclosure(exposed: $0) }]
        for disclosure in disclosures {
            expectWhole { text in
                var review = BotReview()
                review.asks = [.init(
                    id: "ask", kindId: SdkSidecarReviewAskModel, agents: [], disclosure: disclosure(text),
                    isUnread: false, isAccepted: false
                )]
                return VStack(spacing: 0) {
                    BotReviewAsks(review: review, onRetry: {}, onAccept: { _, _ in })
                }
            }
        }
    }

    @Test func aChangedLine() {
        expectWhole { BotDiffText(lines: [.init(kindId: SdkSidecarDiffAdded, text: $0, count: 0)]) }
    }

    @Test func whatAnImportCanReach() {
        expectWhole { text in
            VStack(spacing: 0) { BotSkillReach(reach: disclosure(summary: text)) }
        }
    }
}
#endif
