//
//  NamePageController.swift
//  URnetwork
//
//  The page Name's controller (sdk, sidecar_name_page_view_controller.go), and
//  X's page in the system's browser, whose return it reads. Nothing of a return
//  is logged.
//

import Foundation
import URnetworkSdk

final class NamePageController: SidecarScreenController {
    /// X's page, for the page Name alone
    let browser = NameBrowser()

    private let page: SdkSidecarNamePageViewController
    /// for whom the attempt that is at X is kept, nil for a part of another page
    private let keeper: SdkApi?

    /// `isPage` is false for the banner over Account's list, which claims
    /// nothing.
    init?(_ api: SdkApi, isPage: Bool) {
        guard let page = api.openSidecarNamePageViewController(ApiBrowserSignIn.platform) else { return nil }
        self.page = page
        keeper = isPage ? api : nil
        if isPage, let attempt = NameAttempt.shared.take(for: api) {
            page.restoreAttempt(attempt.text)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = page.add(NamePageChanges(changed))
        return { sub?.close() }
    }

    func start() { page.start() }

    func stop() {
        keepAttempt()
        page.stop()
    }

    func close() {
        keepAttempt()
        page.close()
        Task { @MainActor [browser] in browser.close() }
    }

    func read(after held: NamePageScreen?) -> NamePageScreen? {
        sidecarRead(after: held, from: NamePageScreen(), since: page.getSnapshotSince) { next, snapshot in
            next = NamePageScreen(snapshot)
            return true
        }
    }

    /// The Mac builds a section's pages again on each visit, which can be while
    /// the browser is at X.
    private func keepAttempt() {
        if let keeper {
            NameAttempt.shared.keep(TeamSecret(page.saveAttempt()), for: keeper)
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { page.refresh() }
    func dismissError() { page.dismissError() }

    func openClaim() { page.openClaim() }
    func closeClaim() { page.closeClaim() }
    func continueToX() { page.continueToX() }
    func take(returned: TeamSecret) { page.handleReturn(returned.text) }
    func claim(_ offer: NamePageScreen.Offer) { page.claim(offer.digest) }
    func cancel(_ claim: NamePageScreen.Claim) { page.cancelClaim(claim.id) }
    func setShowsHandle(_ shows: Bool) { page.setShowsHandle(shows) }

    func openHandOver() { page.openHandOver() }
    func setNewName(_ name: String) { page.setNewName(name) }
    func send(_ handOver: NamePageScreen.HandOver) { page.handOverName(handOver.digest) }
    func closeHandOver() { page.closeHandOver() }

    func openObjection() { page.openObjection() }
    func setObjection(text: String, links: String, isAccepted: Bool) {
        page.setObjection(text, links: links, accepted: isAccepted)
    }
    func sendObjection() { page.sendObjection() }
    func closeObjection() { page.closeObjection() }

    func publish(_ address: NamePageScreen.Address) { page.publishAddress(address.host) }
    func end(_ address: NamePageScreen.Address) { page.endAddress(address.host) }

    /// `renamed` runs once for each time the network has another name.
    func whenRenamed(_ renamed: @escaping @MainActor () -> Void) {
        page.setNameChangedListener(NameChanges(renamed))
    }
}

/// The controller's listener, on an sdk thread.
private final class NamePageChanges: NSObject, SdkSidecarNamePageViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func namePageChanged() {
        changed()
    }
}

/// That the network has another name, on an sdk thread.
private final class NameChanges: NSObject, SdkSidecarNameChangedListenerProtocol {
    private let renamed: @MainActor () -> Void

    init(_ renamed: @escaping @MainActor () -> Void) {
        self.renamed = renamed
    }

    func networkNameChanged(_ networkName: String?) {
        Task { @MainActor [renamed] in renamed() }
    }
}

/// The attempt that is at X while no page is there to hold it. It is in memory
/// alone, for the sign-in that began it, and goes with the first page that asks.
final class NameAttempt: @unchecked Sendable {
    static let shared = NameAttempt()

    private let lock = NSLock()
    private var attempt: TeamSecret?
    private weak var owner: SdkApi?

    func keep(_ attempt: TeamSecret?, for api: SdkApi) {
        lock.withLock {
            self.attempt = attempt
            owner = attempt == nil ? nil : api
        }
    }

    func take(for api: SdkApi) -> TeamSecret? {
        lock.withLock {
            defer {
                attempt = nil
                owner = nil
            }
            return owner === api ? attempt : nil
        }
    }
}

/// X's page in the system's browser, opened once for each address that the
/// controller gives.
@MainActor
final class NameBrowser {
    private var pages: TeamSignInPages?
    private var openedVersion: Int64 = 0
    /// which opening it is: one that was taken away says nothing more
    private var visit = 0

    nonisolated init() {}

    /// Opens the page of `screen` where that is a new one, and takes the browser
    /// away once the claim is no longer at X.
    func follow(_ screen: NamePageScreen, _ controller: NamePageController?) {
        if openedVersion < screen.browserVersion {
            openedVersion = screen.browserVersion
            open(screen, controller)
        } else if screen.stepId != SdkSidecarNameStepBrowser, screen.stepId != SdkSidecarNameStepOpening {
            close()
        }
    }

    /// Also for the person who asks for the page again.
    func open(_ screen: NamePageScreen, _ controller: NamePageController?) {
        guard let page = screen.browserPage.flatMap({ URL(string: $0.text) }) else { return }
        close()
        let visit = visit
        let pages = TeamSignInBrowser()
        self.pages = pages
        pages.open(page) { [weak self, weak controller] end in
            guard self?.visit == visit else { return }
            switch end {
            case .returned(let url):
                if let returned = TeamSecret(url.absoluteString) {
                    controller?.take(returned: returned)
                }
            case .left:
                controller?.closeClaim()
            case .failed:
                // the sheet stays, with its button that opens the page again
                break
            }
        }
    }

    func close() {
        visit += 1
        pages?.close()
        pages = nil
    }
}
