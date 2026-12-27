//
//  CleanupController.swift
//  URnetwork
//
//  The Block Wizard, its summary, and one sender to block, as plain values
//  (DESIGN-UI B23, B24, B26; sdk, sidecar_mail_cleanup_view_controller.go).
//

import Foundation
import URnetworkSdk

/// What a cleanup is opened on.
enum CleanupPlace {
    /// B23: the senders of the inboxes, or of Spam
    case senders(isSpam: Bool)
    /// B26: who sent one message
    case sender(messageId: String)
    /// one decision of Blocked senders, changed to `choice`
    case change(key: String, choice: String)

    var isOneSender: Bool {
        if case .sender = self {
            return true
        }
        return false
    }
}

struct CleanupScreen: SidecarScreenValue {
    /// One sender to decide on. It is about someone's mail, so it is never
    /// printed.
    struct Card: Identifiable, CustomStringConvertible, CustomReflectable {
        let id: String
        /// the sender's own claim
        let name: String
        let kind: String
        let isVerified: Bool
        let messageCount: Int
        let openedCount: Int
        let subjects: [String]
        let reasonIds: [String]
        /// why the list is not asked to stop, "" where it is
        let whyId: String
        /// SdkSidecarMailCleanup* values: what was chosen, and what the main
        /// button does
        let choice: String
        let primary: String

        /// the address or the list the key names
        var source: String {
            id.firstIndex(of: ":").map { String(id[id.index(after: $0)...]) } ?? id
        }

        var description: String { "CleanupScreen.Card" }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarMailCleanupPage* value
    var page = ""
    var index = 0
    var cards: [Card] = []
    /// it was begun before, here or on another device
    var isResumed = false
    var canGoBack = false
    var isSaving = false
    /// the card whose choice didn't save
    var failedKey = ""
    var blockedCount = 0
    var keptCount = 0
    var laterCount = 0
    var unsubscribingCount = 0
    /// those who wait outside this cleanup
    var leftCount = 0
    /// names the cards that show, for Done
    var review = ""
    var canFinish = false
    var task = BurnerTask()

    var card: Card? { cards.indices.contains(index) ? cards[index] : nil }
    var isBusy: Bool { isSaving || task.isRunning }
}

final class CleanupController: SidecarScreenController {
    private let sidecar: SdkSidecar
    private let cleanup: SdkSidecarMailCleanupViewController

    init?(_ source: SidecarSource, place: CleanupPlace) {
        guard let cleanup = source.sidecar.openMailCleanupViewController(source.api) else { return nil }
        sidecar = source.sidecar
        self.cleanup = cleanup
        switch place {
        case .senders(let isSpam):
            cleanup.showCleanup(isSpam)
        case .sender(let messageId):
            cleanup.showSender(messageId)
        case .change(let key, let choice):
            cleanup.showChange(key, choice: choice)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = cleanup.add(Changed(changed))
        return { sub?.close() }
    }

    /// On the holder's queue: no card is one of a person in the contacts.
    func start() {
        CleanupContacts.handOver(to: sidecar)
        cleanup.start()
    }
    func stop() { cleanup.stop() }
    func close() { cleanup.close() }

    /// A cleanup is a few cards, so its snapshot is always whole.
    func read(after held: CleanupScreen?) -> CleanupScreen? {
        guard let snapshot = cleanup.getSnapshot(), snapshot.version != held?.version else { return nil }
        var next = CleanupScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.page = snapshot.page
        next.index = snapshot.index
        next.cards = burnerValues(snapshot.cards?.len()) { snapshot.cards?.get($0).map(Self.card) }
        next.isResumed = snapshot.resumed
        next.canGoBack = snapshot.canBack
        next.isSaving = snapshot.saving
        next.failedKey = snapshot.failedKey
        next.blockedCount = snapshot.blockedCount
        next.keptCount = snapshot.keptCount
        next.laterCount = snapshot.laterCount
        next.unsubscribingCount = snapshot.unsubscribingCount
        next.leftCount = snapshot.leftCount
        next.review = snapshot.review
        next.canFinish = snapshot.canFinish
        next.task = BurnerTask(snapshot.task)
        return next
    }

    private static func card(_ card: SdkSidecarMailCleanupCard) -> CleanupScreen.Card {
        .init(
            id: card.key,
            name: card.name,
            kind: card.kind,
            isVerified: card.verified,
            messageCount: card.messageCount,
            openedCount: card.openedCount,
            subjects: burnerValues(card.subjects?.len()) { card.subjects?.get($0) },
            reasonIds: burnerValues(card.reasonIds?.len()) { card.reasonIds?.get($0) },
            whyId: card.whyId,
            choice: card.choice,
            primary: card.primary
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { cleanup.refresh() }
    /// `choice` is an SdkSidecarMailCleanup* value.
    func choose(_ choice: String, for key: String) { cleanup.choose(key, choice: choice) }
    /// To the card before.
    func back() { cleanup.back() }
    /// To a card of the summary, to choose again.
    func edit(_ key: String) { cleanup.editCard(key) }
    /// Blocks. `review` names the cards the person saw.
    func finish(_ review: String) { cleanup.finish(review) }
    func blockSender(_ key: String) { cleanup.blockSender(key) }
    /// The next cleanup.
    func more() { cleanup.more() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailCleanupListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailCleanupChanged() { changed() }
}
