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
        /// whose address that is, "" for one under no network's name
        let networkName: String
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
        let spamModelName: String
        let isSpamReported: Bool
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

    /// A line of the page: a long text is drawn as it is scrolled to.
    struct Block: Identifiable {
        let id: Int
        let runs: [MessageRun]
    }

    struct File: SidecarRow {
        let id: String
        let version: Int64
        /// what the sdk reads it by, 0 where this device can only list it
        let number: Int
        let name: String
        let byteCount: Int64
        /// "PDF", or "" where it has none to show
        let format: String
        /// what its name says it is, where its content is another kind
        let nameFormat: String
        let disagrees: Bool
        /// opening it can run code
        let runs: Bool
        let canSave: Bool
        let canOpen: Bool

        var isWarned: Bool { disagrees || runs }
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
    /// the message as it was sent, empty where its text shows
    var sent: [MailBlock] = []
    /// its text
    var blocks: [Block] = []
    /// an SdkSidecarMailLeftOut* value
    var leftOut = SdkSidecarMailLeftOutNone
    /// whether its text shows instead, nil where that isn't offered
    var showsText: Bool?
    /// an SdkSidecarMailWebPictures* value, and how often the person asked for
    /// them here
    var webPictures = SdkSidecarMailWebPicturesNone
    var webPictureLoad = 0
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
    /// the rule that left the list with this message, an SdkSidecarMailRule*
    /// name, "" for none
    var unsubscribedRuleId = ""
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
            next.sent = Self.sent(snapshot.content?.blocks)
            next.blocks = Self.blocks(snapshot.content)
            next.leftOut = snapshot.content?.leftOut ?? SdkSidecarMailLeftOutNone
            next.headers = burnerValues(snapshot.content?.headers?.len()) { index in
                // a field's own name, which no language changes
                snapshot.content?.headers?.get(index).map { $0.name + ": " + $0.value }
            }.joined(separator: "\n")
        }
        next.showsText = snapshot.canShowAsText ? snapshot.asText : nil
        next.webPictures = snapshot.webPictures
        next.webPictureLoad = snapshot.webPictureLoad
        next.fileCount = snapshot.fileCount
        next.fileByteCount = snapshot.fileByteCount
        next.canSearchFiles = snapshot.canSearchFiles
        next.bar = Self.acts(snapshot.bar)
        next.menu = Self.acts(snapshot.menu)
        next.unsubscribe = snapshot.unsubscribe?.state ?? SdkSidecarMailUnsubscribeNone
        next.canUnsubscribe = snapshot.unsubscribe?.canSend ?? false
        next.unsubscribeErrorId = snapshot.unsubscribe?.errorId ?? ""
        next.unsubscribedRuleId = snapshot.unsubscribedRuleId
        next.notice = snapshot.notice.map(MailNotice.init)
        let fits = next.files.apply(snapshot.fileList) { index in
            snapshot.files?.get(index).map {
                .init(
                    id: $0.key,
                    version: $0.version,
                    number: $0.number,
                    name: $0.name,
                    byteCount: $0.byteCount,
                    format: $0.format,
                    nameFormat: $0.nameFormat,
                    disagrees: $0.disagrees,
                    runs: $0.runs,
                    canSave: $0.canSave,
                    canOpen: $0.canOpen
                )
            }
        }
        return fits ? next : nil
    }

    private static func message(_ message: SdkSidecarMailMessage) -> MessageScreen.Message {
        .init(
            senderName: message.senderName,
            senderAddress: message.senderAddress,
            networkName: message.sent ? "" : SdkSidecarNameOfMailAddress(message.senderAddress),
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
            spamModelName: message.spamModelName,
            isSpamReported: message.spamReported,
            label: message.label,
            labelStatement: message.labelStatement,
            code: message.code,
            codeText: message.codeText,
            replyFrom: message.replyFrom,
            replyBlocked: message.replyBlocked,
            canBlockSender: message.canBlockSender
        )
    }

    private static func sent(_ blocks: SdkSidecarMailBlockList?) -> [MailBlock] {
        burnerValues(blocks?.len()) { index in
            blocks?.get(index).map { block in
                .init(
                    id: index,
                    kind: kind(block),
                    quote: block.quote,
                    list: block.list,
                    isRightToLeft: block.rightToLeft,
                    spans: burnerValues(block.spans?.len()) { at in
                        block.spans?.get(at).map { span in
                            .init(
                                text: span.text,
                                isBold: span.bold,
                                isItalic: span.italic,
                                isStruck: span.strike,
                                isCode: span.code,
                                link: span.link.map(link)
                            )
                        }
                    }
                )
            }
        }
    }

    private static func kind(_ block: SdkSidecarMailBlock) -> MailBlock.Kind {
        switch block.kind {
        case SdkSidecarMailBlockHeading:
            return .heading(level: block.level)
        case SdkSidecarMailBlockItem:
            return .item(number: block.number)
        case SdkSidecarMailBlockPre:
            return .pre
        case SdkSidecarMailBlockRule:
            return .rule
        case SdkSidecarMailBlockPicture:
            guard let picture = block.picture else { return .paragraph }
            return .picture(
                .init(
                    number: picture.number,
                    text: picture.text,
                    width: picture.width,
                    height: picture.height,
                    isInside: picture.inside
                ),
                opens: block.link.map(link)
            )
        default:
            // a kind this build doesn't know is drawn as its words
            return .paragraph
        }
    }

    private static func link(_ link: SdkSidecarMailLink) -> BurnerLink {
        .init(url: link.url, host: link.host, otherHost: link.otherHost, number: link.number)
    }

    // the blocks come in their order, each part naming its own
    private static func blocks(_ content: SdkSidecarMailContent?) -> [MessageScreen.Block] {
        var blocks: [(id: Int, parts: [MessagePart])] = []
        for part in burnerValues(content?.parts?.len(), { content?.parts?.get($0) }) {
            let piece = MessagePart(text: part.text, url: part.url, host: part.host)
            if blocks.last?.id == part.block {
                blocks[blocks.count - 1].parts.append(piece)
            } else {
                blocks.append((id: part.block, parts: [piece]))
            }
        }
        return blocks.map { .init(id: $0.id, runs: MessageRun.runs(of: $0.parts)) }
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
    func showAsText(_ isOn: Bool) { message.show(asText: isOn) }
    /// The pictures on the web: their sender learns of it.
    func loadPictures() { message.loadPictures() }

    /// One of the pictures of message `id`, once it was read: decoded, and off
    /// the main thread.
    func picture(_ number: Int, of id: String) async -> MailPictures.Read {
        await withCheckedContinuation { answer in
            message.readPicture(id, number: number, callback: PictureAnswer { copy in
                switch copy?.errorId {
                case "":
                    answer.resume(returning: MailPictures.decoded(copy?.data))
                case SdkSidecarMailPictureRefused:
                    answer.resume(returning: .refused)
                default:
                    answer.resume(returning: .failed)
                }
            })
        }
    }

    /// One of the files of message `id`, written where only this app reads it,
    /// until `dropFile`, another file or another message.
    func file(_ number: Int, of id: String) async -> MailFileCopy {
        await withCheckedContinuation { answer in
            message.readFile(id, number: number, directory: MailFiles.received.path, callback: FileAnswer { copy in
                guard let copy else {
                    answer.resume(returning: .failed)
                    return
                }
                answer.resume(returning: MailFileCopy(
                    url: copy.errorId.isEmpty ? URL(fileURLWithPath: copy.path) : nil,
                    isUnmarked: copy.unmarked,
                    errorId: copy.errorId,
                    receiver: copy.receiver
                ))
            })
        }
    }
    func dropFile() { message.dropFile() }

    func searchFiles(_ query: String) { message.searchFiles(query) }
    func loadMoreFiles() { message.loadMoreFiles() }
    func undo(_ notice: MailNotice) { message.undo(notice.number) }
    func dismiss(_ notice: MailNotice) { message.dismissNotice(notice.number) }
    func answerReport(_ notice: MailNotice, _ isReported: Bool) {
        message.answerSpamReport(notice.number, report: isReported)
    }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailMessageListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailMessageChanged() { changed() }
}

/// Hears once, on an sdk thread.
private final class PictureAnswer: NSObject, SdkSidecarMailPictureCallbackProtocol {
    private let answer: (SdkSidecarMailPictureCopy?) -> Void
    init(_ answer: @escaping (SdkSidecarMailPictureCopy?) -> Void) { self.answer = answer }
    func result(_ result: SdkSidecarMailPictureCopy?, err: Error?) { answer(result) }
}

/// Hears once, on an sdk thread.
private final class FileAnswer: NSObject, SdkSidecarMailFileCallbackProtocol {
    private let answer: (SdkSidecarMailFileCopy?) -> Void
    init(_ answer: @escaping (SdkSidecarMailFileCopy?) -> Void) { self.answer = answer }
    func result(_ result: SdkSidecarMailFileCopy?, err: Error?) { answer(result) }
}
