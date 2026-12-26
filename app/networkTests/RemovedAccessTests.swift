//
//  RemovedAccessTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What a removed device may still open: what each entry says and offers, and
/// that nobody is told that an old sign-in ended before the service said so.
struct RemovedAccessTests {

    private func text(_ key: String) -> RemovedAccessWords.Line { .text(sidecarText(key)) }

    private func connection(_ change: (inout RemovedAccess) -> Void = { _ in }) -> RemovedAccess {
        var entry = RemovedAccess(id: "c", label: "Work mail", serviceName: "Google", accountName: "ada@harbor.example")
        entry.canReplace = true
        change(&entry)
        return entry
    }

    private func calendar(_ formId: String, _ change: (inout RemovedAccess) -> Void = { _ in }) -> RemovedAccess {
        var entry = RemovedAccess(id: "k", kindId: SdkSidecarReplaceCalendar, label: "Home", formId: formId, host: "caldav.example")
        change(&entry)
        return entry
    }

    // MARK: the section

    @Test func aReadThatFailedIsNeverNothing() {
        for body in [KitBody.failed, .unavailable] {
            #expect(RemovedAccessWords.missing(KitShown(body: body)) == sidecarText("removed_access_failed"))
        }
        for body in [KitBody.skeleton, .empty, .content] {
            #expect(RemovedAccessWords.missing(KitShown(body: body)) == nil)
        }
    }

    @Test func otherDevicesLeadsThereAndAlsoWhereItCouldNotBeRead() {
        var screen = OtherDevicesScreen()
        #expect(OtherDevicesWords.removedAccess(screen) == nil)
        screen.removedShown = KitShown(body: .empty)
        #expect(OtherDevicesWords.removedAccess(screen) == nil)
        screen.removedShown = KitShown(body: .content)
        #expect(OtherDevicesWords.removedAccess(screen) == sidecarText("removed_access_intro"))
        screen.removedShown = KitShown(body: .unavailable)
        #expect(OtherDevicesWords.removedAccess(screen) == sidecarText("removed_access_failed"))
    }

    @Test func aRowNamesTheServiceTheAccountAndTheDevices() throws {
        let row = try #require(RemovedAccessWords.row(connection { $0.deviceNames = ["Old laptop", "Tablet"] }))
        for words in ["Google", "ada@harbor.example", "Old laptop", "Tablet"] {
            #expect(row.contains(words))
        }
        let unnamed = try #require(RemovedAccessWords.row(calendar(SdkSidecarCalendarFormIcs)))
        #expect(unnamed.contains("caldav.example"))
        #expect(unnamed.contains(sidecarText("remote_harnesses_unnamed")))
    }

    // MARK: an entry's page

    @Test func aConnectionSaysWhatReplaceDoes() {
        let entry = connection { $0.isHeld = true; $0.isLostOrStolen = true; $0.isRenewed = true }
        #expect(RemovedAccessWords.lines(entry) == [
            text("removed_access_held"), .devices(sidecarText("remote_harnesses_unnamed")),
            text("other_device_gone"), text("removed_access_renewed"),
            .text(sidecarText("plans_replace_body", sidecarName("Google"))),
        ])
        #expect(entry.offersReplace)
        #expect(!entry.offersSetAgain)
    }

    /// A service that ends no single sign-in has the person do it first.
    @Test func whereTheServiceEndsNoneThePersonGoesThereFirst() {
        let entry = connection {
            $0.keepsOld = true
            $0.pageUrl = "https://account.example/apps"
        }
        let first = sidecarText("removed_access_page_first", sidecarName("Google"))
        #expect(RemovedAccessWords.lines(entry).last == .text(first))
        // the question before Replace says the same
        #expect(RemovedAccessWords.replacing(entry) == first)
        #expect(entry.page != nil)
        #expect(connection { $0.pageUrl = "http://account.example/apps" }.page == nil)
        #expect(connection().page == nil)
    }

    /// A person's own service can end no sign-in and name no page: nothing says
    /// that Replace ends the old one.
    @Test func aServiceWithoutAPageIsNotSaidToEndTheOldSignIn() {
        let entry = connection { $0.keepsOld = true }
        #expect(RemovedAccessWords.replacing(entry) == sidecarText("removed_access_page_first", sidecarName("Google")))
        #expect(entry.page == nil)
        // and a page alone is no word that it keeps it
        let ends = connection { $0.pageUrl = "https://account.example/apps" }
        #expect(RemovedAccessWords.replacing(ends) == sidecarText("plans_replace_body", sidecarName("Google")))
    }

    @Test func oneThatIsConnectedElsewhereHasNoReplaceHere() {
        let entry = connection { $0.canReplace = false }
        #expect(!entry.offersReplace)
        #expect(RemovedAccessWords.lines(entry).last == text("removed_access_elsewhere"))
    }

    @Test func aCalendarSaysWhereItsPasswordOrAddressEnds() {
        let caldav = calendar(SdkSidecarCalendarFormCaldav) { $0.reachId = SdkSidecarCalendarReachIcloud }
        #expect(RemovedAccessWords.lines(caldav) == [
            text("removed_access_maybe"), .devices(sidecarText("remote_harnesses_unnamed")),
            text("calendar_add_reach_icloud"), text("removed_access_calendar_again"),
        ])
        #expect(caldav.offersSetAgain)
        #expect(!caldav.offersReplace)
        let gone = calendar(SdkSidecarCalendarFormIcs) { $0.isGone = true }
        #expect(!gone.offersSetAgain)
        #expect(RemovedAccessWords.lines(gone).suffix(2) == [
            text("removed_access_gone"), text("removed_access_calendar_address"),
        ])
    }

    /// Its name, its devices and Dismiss, which every entry has.
    @Test func anUnknownKindOrFormOffersNothingElse() {
        for entry in [connection { $0.kindId = "moon" }, calendar("moon")] {
            #expect(!entry.offersReplace)
            #expect(!entry.offersSetAgain)
            #expect(RemovedAccessWords.lines(entry) == [.devices(sidecarText("remote_harnesses_unnamed"))])
        }
    }

    // MARK: how it went

    private func notice(_ id: String, _ errorId: String = "", _ text: String = "") -> String? {
        var screen = ConnectedServicesScreen()
        screen.noticeId = id
        screen.noticeName = "Work mail"
        screen.noticeErrorId = errorId
        screen.noticeText = text
        return ConnectedServicesWords.notice(screen)
    }

    @Test func onlyReplacedSaysThatOldSignInsEnded() {
        let name = sidecarName("Work mail")
        #expect(notice(SdkSidecarConnectionNoticeReplaced) == sidecarText("removed_access_replaced", name))
        #expect(notice(SdkSidecarConnectionNoticeReplacedOldStands)
            == sidecarText("removed_access_replaced_old_stands", name))
        #expect(notice(SdkSidecarConnectionNoticeRefused, SdkSidecarConnectionErrorNotRevoked)
            == sidecarText("removed_access_not_ended"))
        #expect(notice(SdkSidecarConnectionNoticeRefused) == sidecarText("connections_refused"))
        #expect(notice(SdkSidecarConnectionNoticeCheck) == sidecarText("connections_check"))
    }

    @Test func anUnfinishedReplaceSaysThatAgentsWaitAndWhy() {
        let unfinished = sidecarText("removed_access_replace_unfinished", sidecarName("Work mail"))
        #expect(notice(SdkSidecarConnectionNoticeReplaceUnfinished) == unfinished)
        #expect(notice(SdkSidecarConnectionNoticeReplaceUnfinished, SdkSidecarConnectionErrorExpired)
            == unfinished + "\n" + sidecarText("connections_expired"))
    }
}
