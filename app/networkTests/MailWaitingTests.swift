//
//  MailWaitingTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Mail that the network's storage takes nothing of now: it stands over the
/// list and is no part of it. MailWaiting takes no act of a message, so none of it can open.
struct MailWaitingTests {

    private func row(_ id: String, inbox: String = "", files: Int = 0) -> MailRow {
        let row = SdkSidecarMailRow()
        row.key = id
        row.senderAddress = "ada@example.com"
        row.subject = "Plans"
        row.inboxName = inbox
        row.attachmentCount = files
        return MailRow(row)
    }

    @Test func nothingIsSaidWhereNoneWaits() {
        #expect(!MailListScreen().hasWaiting)
    }

    @Test func whatWaitsIsNoPartOfTheList() {
        var screen = MailListScreen()
        screen.waiting = [row("1"), row("2")]
        #expect(screen.hasWaiting)
        #expect(screen.mail.rows.isEmpty)
        #expect(screen.days.isEmpty)
    }

    /// The sdk can know that more waits than it names, also where it names none.
    @Test func moreThatWaitsIsSaidWithoutARow() {
        var screen = MailListScreen()
        screen.hasMoreWaiting = true
        #expect(screen.hasWaiting)
    }

    @Test func aRowSaysItsInboxAndItsFilesAndLeavesNoEmptyLine() {
        #expect(MailWords.waiting(row("1")) == nil)
        #expect(MailWords.waiting(row("1", inbox: "Shop")) == burnerAddress("Shop"))
        #expect(MailWords.waiting(row("1", files: 2)) == sidecarText("burner_attachments", 2))
    }
}
