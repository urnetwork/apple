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

    private func file(_ id: Int64, isShown: Bool = false) -> ApprovalFiles.File {
        .init(id: id, name: "log \(id).txt", byteCount: 10, sha256: "hash \(id)", isInText: false, isShown: isShown)
    }

    /// Which files were seen is the sdk's to say. The page only says that one is
    /// missing.
    @Test func aMessageWaitsForEachOfItsFiles() {
        #expect(!ApprovalFiles(files: [], isWithheld: false).waits)
        #expect(ApprovalFiles(files: [file(0, isShown: true), file(1)], isWithheld: false).waits)
        #expect(!ApprovalFiles(files: [file(0, isShown: true), file(1, isShown: true)], isWithheld: false).waits)
        // this device doesn't hold them: there is nothing to open here
        #expect(!ApprovalFiles(files: [file(0)], isWithheld: true).waits)
    }

    /// An opened file makes no other request of it, or the page would start anew.
    @Test func aRequestStaysTheSameAsItsFilesAreSeen() {
        let before = asked(ApprovalFiles(files: [file(1)], isWithheld: false))
        let after = asked(ApprovalFiles(files: [file(1, isShown: true)], isWithheld: false))
        #expect(before.asked == after.asked)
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
