//
//  MessageController.swift
//  URnetwork
//
//  A message as plain values, and what the person can do with it (DESIGN-UI
//  B12, B19; sdk, sidecar_mail_message_view_controller.go).
//

import Foundation
import URnetworkSdk

struct MessageScreen: SidecarScreenValue, CustomStringConvertible {
    /// All of it but its words.
    struct Message {
        /// the sender's own claim, and the address that it is beside
        let senderName: String
        let senderAddress: String
        let senderInitial: String
        let senderColor: Int
        let subject: String
        let date: Date?
        let address: String
        /// the category it landed in, by its label and as it is called
        let category: String
        let categoryName: String
        let isInTrash: Bool
        let isInSpam: Bool
        let spamReason: String
        let spamPercent: Int
        /// an SdkSidecarMailLabel* value, and the receiver's words on what it
        /// rests on
        let label: String
        let labelStatement: String
        let code: String
        let codeText: String
        let replyFrom: String
        /// an SdkSidecarMailReply* value
        let replyBlocked: String
        let canBlockSender: Bool
    }

    /// Text, or an address on the web with whose it is.
    struct Part {
        let text: String
        let url: String
        let host: String
    }

    /// A line of the page: a long text is drawn as it is scrolled to.
    struct Block: Identifiable {
        let id: Int
        var parts: [Part]
    }

    struct File: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let byteCount: Int64
    }

    /// What the person can do: an SdkSidecarMailAct* or SdkSidecarMailChange*
    /// value, and whether the screen closes on it.
    struct Act: Identifiable {
        let id: String
        let leaves: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var message: Message?
    /// the sender's words
    var blocks: [Block] = []
    /// the message's own header fields
    var headers = ""
    var files = SidecarRows<File>()
    var fileCount = 0
    var fileByteCount: Int64 = 0
    var canSearchFiles = false
    var bar: [Act] = []
    var menu: [Act] = []
    /// an SdkSidecarMailUnsubscribe* value, and the refusal's id
    var unsubscribe = SdkSidecarMailUnsubscribeNone
    var canUnsubscribe = false
    var unsubscribeErrorId = ""
    var notice: MailNotice?

    /// It is someone's mail, so it is never printed.
    var description: String { "MessageScreen" }
}

final class MessageController: SidecarScreenController {
    private let message: SdkSidecarMailMessageViewController

    init?(_ source: SidecarSource, id: String) {
        guard let message = source.sidecar.openMailMessageViewController(source.api) else { return nil }
        self.message = message
        message.showMessage(id)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = message.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { message.start() }
    func stop() { message.stop() }
    func close() { message.close() }

    func read(after held: MessageScreen?) -> MessageScreen? {
        guard let snapshot = message.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? MessageScreen(), snapshot) { return next }
        return message.getSnapshotSince(0).flatMap { Self.next(MessageScreen(), $0) }
    }

    private static func next(_ held: MessageScreen, _ snapshot: SdkSidecarMailMessageSnapshot) -> MessageScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.message = snapshot.message.map(Self.message)
        if !snapshot.keepContent {
            next.blocks = Self.blocks(snapshot.content)
            next.headers = burnerValues(snapshot.content?.headers?.len()) { index in
                // a field's own name, which no language changes
                snapshot.content?.headers?.get(index).map { $0.name + ": " + $0.value }
            }.joined(separator: "\n")
        }
        next.fileCount = snapshot.fileCount
        next.fileByteCount = snapshot.fileByteCount
        next.canSearchFiles = snapshot.canSearchFiles
        next.bar = Self.acts(snapshot.bar)
        next.menu = Self.acts(snapshot.menu)
        next.unsubscribe = snapshot.unsubscribe?.state ?? SdkSidecarMailUnsubscribeNone
        next.canUnsubscribe = snapshot.unsubscribe?.canSend ?? false
        next.unsubscribeErrorId = snapshot.unsubscribe?.errorId ?? ""
        next.notice = snapshot.notice.map(MailNotice.init)
        let fits = next.files.apply(snapshot.fileList) { index in
            snapshot.files?.get(index).map {
                .init(id: $0.key, version: $0.version, name: $0.name, byteCount: $0.byteCount)
            }
        }
        return fits ? next : nil
    }

    private static func message(_ message: SdkSidecarMailMessage) -> MessageScreen.Message {
        .init(
            senderName: message.senderName,
            senderAddress: message.senderAddress,
            senderInitial: message.senderInitial,
            senderColor: message.senderColor,
            subject: message.subject,
            date: sidecarDate(millis: message.timeMillis),
            address: message.address,
            category: message.category,
            categoryName: message.categoryName,
            isInTrash: message.inTrash,
            isInSpam: message.inSpam,
            spamReason: message.spamReason,
            spamPercent: message.spamPercent,
            label: message.label,
            labelStatement: message.labelStatement,
            code: message.code,
            codeText: message.codeText,
            replyFrom: message.replyFrom,
            replyBlocked: message.replyBlocked,
            canBlockSender: message.canBlockSender
        )
    }

    // the blocks come in their order, each part naming its own
    private static func blocks(_ content: SdkSidecarMailContent?) -> [MessageScreen.Block] {
        var blocks: [MessageScreen.Block] = []
        for part in burnerValues(content?.parts?.len(), { content?.parts?.get($0) }) {
            let piece = MessageScreen.Part(text: part.text, url: part.url, host: part.host)
            if blocks.last?.id == part.block {
                blocks[blocks.count - 1].parts.append(piece)
            } else {
                blocks.append(.init(id: part.block, parts: [piece]))
            }
        }
        return blocks
    }

    private static func acts(_ acts: SdkSidecarMailActList?) -> [MessageScreen.Act] {
        burnerValues(acts?.len()) { index in
            acts?.get(index).map { .init(id: $0.act, leaves: $0.leaves) }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { message.refresh() }
    func change(_ act: String) { message.change(act) }
    func unsubscribe() { message.unsubscribe() }
    func searchFiles(_ query: String) { message.searchFiles(query) }
    func loadMoreFiles() { message.loadMoreFiles() }
    func undo(_ notice: MailNotice) { message.undo(notice.number) }
    func dismiss(_ notice: MailNotice) { message.dismissNotice(notice.number) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailMessageListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailMessageChanged() { changed() }
}
