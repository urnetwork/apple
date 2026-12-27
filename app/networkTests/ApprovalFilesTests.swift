//
//  ApprovalFilesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The files of a message to support, and an answer that is not out yet.
@MainActor
struct ApprovalFilesTests {
    private func asked(_ files: ApprovalFiles?) -> PendingApproval {
        var approval = PendingApproval(SdkSidecarApprovalDetail())
        approval.files = files
        return approval
    }

    private func file(_ id: Int64, isInText: Bool = false) -> ApprovalFiles.File {
        .init(id: id, name: "log \(id).txt", byteCount: 10, sha256: "hash \(id)", isInText: isInText)
    }

    @Test func aMessageGoesOnlyOnceEachOfItsFilesWasSeen() {
        let seen = ApprovalFilesSeen()
        #expect(seen.holdsAll(of: asked(nil)))
        let approval = asked(ApprovalFiles(files: [file(0, isInText: true), file(1), file(2)], isWithheld: false))
        #expect(!seen.holdsAll(of: approval))
        seen.add(file(1), of: approval.approvalId)
        #expect(!seen.holdsAll(of: approval))
        // another request's is not this one's
        seen.add(file(2), of: "another")
        #expect(!seen.holdsAll(of: approval))
        seen.add(file(2), of: approval.approvalId)
        #expect(seen.holdsAll(of: approval))
        seen.forget(approval.approvalId)
        #expect(!seen.holdsAll(of: approval))
    }

    @Test func filesThatThisDeviceDoesNotHoldTakeNoYes() {
        let approval = asked(ApprovalFiles(files: [file(0, isInText: true)], isWithheld: true))
        #expect(!ApprovalFilesSeen().holdsAll(of: approval))
    }

    /// Another file makes another request: what was read of it so far is not
    /// what the person agrees to.
    @Test func aRequestIsAnotherOneWithOtherFiles() {
        let one = asked(ApprovalFiles(files: [file(1)], isWithheld: false))
        let other = asked(ApprovalFiles(files: [file(2)], isWithheld: false))
        #expect(one.asked != other.asked)
    }

    @Test func anAnswerThatIsNotOutIsNeverSaidToBeRefused() {
        let unsent = sidecarText("bot_run_approval_unsent")
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeUnsent, text: "") == unsent)
        #expect(BotApprovalWords.outcome(SdkSidecarApprovalsOutcomeUnsent) == unsent)
        let first = sidecarText("approval_files_first")
        #expect(PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeFiles, text: "") == first)
        #expect(BotApprovalWords.outcome(SdkSidecarApprovalsOutcomeFiles) == first)
    }

    @Test func aRefusalSaysWhatTheStorageWaitsFor() {
        #expect(
            PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeRefused, text: "", reasonId: SdkSidecarVaultKeyWaiting)
                == sidecarText("storage_key_other_device")
        )
        #expect(
            PendingApprovalWords.outcome(id: SdkSidecarApprovalsOutcomeRefused, text: "")
                == sidecarText("approval_outcome_refused")
        )
    }
}
