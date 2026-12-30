//
//  ComposeController.swift
//  URnetwork
//
//  A message being written, and what became of it once it went, as plain
//  values (DESIGN-UI B12; sdk, sidecar_mail_compose_view_controller.go).
//

import Foundation
import URnetworkSdk

/// What a message is written for.
enum ComposePlace {
    /// from an inbox's address, "" for none
    case new(from: String)
    case reply(messageId: String)
    case forward(messageId: String)
    /// as a link of a message asks for it, by its number there
    case link(messageId: String, number: Int)
    /// one the Outbox holds, by its key
    case kept(key: String)
}

/// Where the message is in the Outbox, for the next controller to go on with
/// it: another Sidecar may open under the screen. A controller is opened off
/// the main actor.
final class ComposeKept: @unchecked Sendable {
    private let lock = NSLock()
    private var heldKey = ""

    /// "" for a form the person left as it came
    var key: String {
        get { lock.withLock { heldKey } }
        set { lock.withLock { heldKey = newValue } }
    }
}

/// The last text the controller gave a field, and the edit it is the answer
/// to. It stays until the next one. Never printed: it is someone's message.
struct ComposeFill: CustomStringConvertible {
    var count = 0
    var text = ""
    var number: Int64 = 0

    mutating func take(_ field: SdkSidecarMailField?) {
        guard let field, field.given else { return }
        count += 1
        text = field.text
        number = field.number
    }

    var description: String { "ComposeFill" }
}

/// A size's number, ten times over, and its unit.
struct MailSize: Equatable {
    let tenths: Int64
    let fractionDigitCount: Int
    /// an SdkSidecarMailSize* value
    let unit: String

    init(_ size: SdkSidecarMailSize) {
        tenths = size.tenths
        fractionDigitCount = size.fractionDigitCount
        unit = size.unit
    }
}

struct ComposeScreen: SidecarScreenValue, CustomStringConvertible {
    struct Recipient: Identifiable {
        let address: String
        let isBad: Bool
        var id: String { address }
    }

    struct Recipients {
        var entered: [Recipient] = []
        var typed = ComposeFill()
    }

    /// What the app says above a message that is answered or sent on.
    struct Quote: Equatable {
        let kind: String
        let sender: String
        let date: Date?
    }

    /// What sending it would meet at one domain.
    struct Line: Identifiable {
        let id: Int
        let domain: String
        /// an SdkSidecarMailSendLine* value
        let kind: String
        let size: MailSize?
        let cap: MailSize?
        let delayHourCount: Int64
        let delayMinuteCount: Int64
    }

    struct Sent {
        /// an SdkSidecarMailOutbox* value
        let state: String
        let from: String
        let subject: String
        let shown: KitShown
        let domains: [SentDomain]
        let inside: [String]
        let isInsideDelivered: Bool
        /// this app itself still sends it, while it is open
        let keepsOpen: Bool
        /// it waits for a computer to send it, and can be taken back
        let canCancel: Bool
        let isCancelling: Bool
        /// why the last try to take it back failed, "" for none
        let cancelErrorId: String
        /// a domain never said whether it took it
        let canSendAgain: Bool
        let canRemove: Bool
    }

    struct SentDomain: Identifiable {
        let domain: String
        let recipients: [String]
        /// an SdkSidecarMailOutcome* value
        let outcome: String
        let size: MailSize?
        let cap: MailSize?
        let retryAt: Date?
        let replyCode: Int
        /// an active edge could read it
        let isReadable: Bool
        /// its mail server only couldn't be authenticated, so the person may
        /// allow the domain for some days. Nobody may allow another refusal
        var canAllow = false
        /// the limit of this network that holds it back or refused it, nil
        /// for none
        var limit: LimitLine?
        var id: String { domain }
    }

    /// A file that goes along, is still being copied, or isn't attached.
    struct File: Identifiable {
        let id: String
        let name: String
        /// "PDF", or "" where it has none to show
        let format: String
        let byteCount: Int64
        /// only its name is known yet
        let isReading: Bool
        /// The message was closed while it was being copied, or it couldn't be:
        /// only its name is known, and nothing sends the message until it is
        /// taken off or copied again
        let isMissing: Bool
    }

    var version: Int64 = 0
    /// an SdkSidecarMailCompose* value: new, reply or forward
    var kind = ""
    /// an SdkSidecarMailComposeState* value
    var state = ""
    var key = ""
    var shown = KitShown.loading
    var quote: Quote?
    /// rises each time the form is filled in
    var startNumber: Int64 = 0
    var from = ""
    var froms: [String] = []
    /// an answer from the category that the message came to, and from no other
    /// address: its reader learns none of the person's
    var isFromCategory = false
    var to = Recipients()
    var cc = Recipients()
    var bcc = Recipients()
    var subject = ComposeFill()
    var text = ComposeFill()
    var hasTooMany = false
    var recipientMaxCount = 0
    var isTextFull = false
    /// mail to other people's addresses needs a computer, and there is none
    var needsComputer = false
    var lines: [Line] = []
    var isCheckFailed = false
    var isCheckRefused = false
    var isLocked = false
    var isSending = false
    var isWaiting = false
    var isOnApproval = false
    var isRefused = false
    var errorId = ""
    /// when this same message was sent before, nil but where that is why it
    /// wasn't sent now
    var sentBeforeAt: Date?
    var isMaybeSent = false
    /// sent again on purpose: it could arrive twice
    var isAgain = false
    var canSend = false
    var canEdit = false
    var canDiscard = false
    /// a link of a message filled it in, and not the person
    var isFromLink = false
    /// it is there after the app closes
    var isKept = false
    var files: [File] = []
    var fileMaxCount = 0
    /// of all of them together
    var filesMaxByteCount: Int64 = 0
    var canAttach = false
    /// files of the message that is sent on are missing, and may come after all
    var canCopyFilesAgain = false
    /// an SdkSidecarMailAttach* value for the last file that isn't attached,
    /// and its name
    var attachErrorId = ""
    var attachErrorName = ""
    /// the person's choice that their approval sends it, nil where this device
    /// can't do that
    var sendWhenApproved: Bool?
    var sent: Sent?

    /// It is someone's message, so it is never printed.
    var description: String { "ComposeScreen" }
}

final class ComposeController: SidecarScreenController {
    private let compose: SdkSidecarMailComposeViewController

    init?(_ source: SidecarSource, place: ComposePlace, kept: ComposeKept) {
        guard let compose = source.sidecar.openMailComposeViewController(source.api) else { return nil }
        self.compose = compose
        let key = kept.key
        switch place {
        case _ where !key.isEmpty:
            compose.continue(key)
        case .new(let from):
            compose.write(from)
        case .reply(let messageId):
            compose.reply(messageId)
        case .forward(let messageId):
            compose.forward(messageId)
        case .link(let messageId, let number):
            compose.write(fromLink: messageId, number: number)
        case .kept(let key):
            compose.continue(key)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = compose.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { compose.start() }
    func stop() { compose.stop() }
    func close() { compose.close() }

    func read(after held: ComposeScreen?) -> ComposeScreen? {
        compose.getSnapshotSince(held?.version ?? 0).map { Self.next(held ?? ComposeScreen(), $0) }
    }

    private static func next(_ held: ComposeScreen, _ snapshot: SdkSidecarMailComposeSnapshot) -> ComposeScreen {
        var next = held
        next.version = snapshot.version
        next.kind = snapshot.kind
        next.state = snapshot.state
        next.key = snapshot.key
        next.shown = KitShown(snapshot.read)
        next.quote = snapshot.quote.map {
            .init(
                kind: $0.kind,
                sender: $0.senderName.isEmpty ? $0.senderAddress : $0.senderName,
                date: sidecarDate(millis: $0.timeMillis)
            )
        }
        next.startNumber = snapshot.startNumber
        next.from = snapshot.from
        next.froms = snapshot.froms.map(sidecarStrings) ?? []
        next.isFromCategory = snapshot.fromCategory
        take(snapshot.to, &next.to)
        take(snapshot.cc, &next.cc)
        take(snapshot.bcc, &next.bcc)
        next.subject.take(snapshot.subject)
        next.text.take(snapshot.text)
        next.hasTooMany = snapshot.tooMany
        next.recipientMaxCount = snapshot.recipientMaxCount
        next.isTextFull = snapshot.textFull
        next.needsComputer = snapshot.needsComputer
        next.lines = burnerValues(snapshot.lines?.len()) { index in
            snapshot.lines?.get(index).map {
                .init(
                    id: index,
                    domain: $0.domain,
                    kind: $0.kind,
                    size: $0.size.map(MailSize.init),
                    cap: $0.cap.map(MailSize.init),
                    delayHourCount: $0.delayHourCount,
                    delayMinuteCount: $0.delayMinuteCount
                )
            }
        }
        next.isCheckFailed = snapshot.checkFailed
        next.isCheckRefused = snapshot.checkRefused
        next.isLocked = snapshot.locked
        next.isSending = snapshot.sending
        next.isWaiting = snapshot.waiting
        next.isOnApproval = snapshot.onApproval
        next.isRefused = snapshot.refused
        next.errorId = snapshot.errorId
        next.sentBeforeAt = sidecarDate(millis: snapshot.sentBeforeMillis)
        next.isMaybeSent = snapshot.maybeSent
        next.isAgain = snapshot.again
        next.canSend = snapshot.canSend
        next.canEdit = snapshot.canEdit
        next.canDiscard = snapshot.canDiscard
        next.isFromLink = snapshot.fromLink
        next.isKept = snapshot.kept
        next.files = burnerValues(snapshot.files?.len()) { index in
            snapshot.files?.get(index).map {
                .init(
                    id: $0.id_,
                    name: $0.name,
                    format: $0.format,
                    byteCount: $0.byteCount,
                    isReading: $0.reading,
                    isMissing: $0.missing
                )
            }
        }
        next.fileMaxCount = snapshot.fileMaxCount
        next.filesMaxByteCount = snapshot.filesMaxByteCount
        next.canAttach = snapshot.canAttach
        next.canCopyFilesAgain = snapshot.canCopyFilesAgain
        next.attachErrorId = snapshot.attachErrorId
        next.attachErrorName = snapshot.attachErrorName
        next.sendWhenApproved = snapshot.offersSendWhenApproved ? snapshot.sendWhenApproved : nil
        next.sent = snapshot.sent.map(Self.sent)
        return next
    }

    private static func take(_ field: SdkSidecarMailRecipientField?, _ recipients: inout ComposeScreen.Recipients) {
        recipients.entered = burnerValues(field?.entered?.len()) { index in
            field?.entered?.get(index).map { .init(address: $0.address, isBad: $0.bad) }
        }
        recipients.typed.take(field?.typed)
    }

    private static func sent(_ sent: SdkSidecarMailSent) -> ComposeScreen.Sent {
        .init(
            state: sent.state,
            from: sent.from,
            subject: sent.subject,
            shown: KitShown(sent.read),
            domains: burnerValues(sent.domains?.len()) { index in
                sent.domains?.get(index).map {
                    .init(
                        domain: $0.domain,
                        recipients: $0.recipients.map(sidecarStrings) ?? [],
                        outcome: $0.outcome,
                        size: $0.size.map(MailSize.init),
                        cap: $0.cap.map(MailSize.init),
                        retryAt: sidecarDate(millis: $0.retryAtMillis),
                        replyCode: $0.replyCode,
                        isReadable: $0.readable,
                        canAllow: $0.canAllow,
                        limit: $0.limit.map(LimitLine.init)
                    )
                }
            },
            inside: sent.inside.map(sidecarStrings) ?? [],
            isInsideDelivered: sent.insideDelivered,
            keepsOpen: sent.keepOpen,
            canCancel: sent.canCancel,
            isCancelling: sent.cancelling,
            cancelErrorId: sent.cancelErrorId,
            canSendAgain: sent.canSendAgain,
            canRemove: sent.canRemove
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { compose.refresh() }
    /// the app's words above what is answered, once
    func setQuoteLine(_ line: String) { compose.setQuoteLine(line) }
    func setFrom(_ address: String) { compose.setFrom(address) }
    /// `field` is an SdkSidecarMailRecipients* value; `number` counts the
    /// app's edits of it.
    func setRecipientText(_ text: String, in field: String, number: Int64) {
        compose.setRecipientText(field, text: text, number: number)
    }
    /// The person is done with a field of addresses.
    func enterRecipients(in field: String) { compose.enterRecipients(field) }
    func removeRecipient(_ address: String, from field: String) { compose.removeRecipient(field, address: address) }
    func setSubject(_ text: String, number: Int64) { compose.setSubject(text, number: number) }
    func setText(_ text: String, number: Int64) { compose.setText(text, number: number) }
    /// Names a file that the app is about to copy, and answers its row's id.
    func expectCopy(_ name: String) -> String { compose.expectCopy(name) }
    /// The app's own copy for that row, which the sdk removes; "" where there is
    /// none.
    func attachExpected(_ id: String, at path: String) { compose.attachExpected(id, path: path) }
    func removeFile(_ id: String) { compose.removeFile(id) }
    /// Those of the message that is sent on, which couldn't be copied.
    func copyFilesAgain() { compose.copyFilesAgain() }
    func checkAgain() { compose.checkAgain() }
    func setSendWhenApproved(_ isOn: Bool) { compose.setSendWhenApproved(isOn) }
    func sendMail() { compose.send() }
    /// Sends a message that was sent before all the same: the person's own act.
    func sendAnyway() { compose.sendAnyway() }
    func edit() { compose.edit() }
    func discard() { compose.discard() }
    /// Takes back what waits for a computer to send it.
    func cancelSend() { compose.cancelSend() }
    /// The page is a form again, for those who never said whether they took it.
    func sendAgain() { compose.sendAgain() }
    /// The same to that domain's people alone, once the person allowed it: a
    /// form that they look at and send.
    func write(toAllowed domain: String) { compose.send(toAllowed: domain) }
    func retryOutcomes() { compose.retryOutcomes() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailComposeListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailComposeChanged() { changed() }
}
