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
            message: message, options: [.init(option: option, choiceId: "", price: nil)], placeholder: "", text: "",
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
        expectWhole { text in
            BotApprovalCard(
                approval: .init(
                    id: "one", version: 1, agentId: "agent", runId: "run", at: nil, text: text, isTainted: false,
                    canApprove: true, canDeny: true, isDeciding: false, outcomeId: "", outcomeText: ""
                ),
                controller: nil
            )
        }
    }
}
#endif
