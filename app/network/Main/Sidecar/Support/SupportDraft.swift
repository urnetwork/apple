//
//  SupportDraft.swift
//  URnetwork
//
//  The message to support that is being written, from one controller to the
//  next: the conversation's, and the form's while no Sidecar can start. Only
//  the app's memory has it, since it is the person's own words, and the sdk
//  gives it back to the same person alone.
//

import Foundation

/// A controller that a message is written with.
protocol SupportWriter: AnyObject {
    /// the form's, not the conversation's
    var isForm: Bool { get }

    /// Takes the message of one that ended.
    func restore(_ message: String)
}

final class SupportDraft: @unchecked Sendable {
    static let shared = SupportDraft()

    private let lock = NSLock()
    private var saved = ""
    private var ownerId: ObjectIdentifier?
    /// the last one that opened or came back, while it runs
    private weak var running: SupportWriter?

    /// A new one opened, and has what was kept from now on: "" for nothing.
    func take(by writer: SupportWriter) -> String {
        lock.withLock {
            defer {
                saved = ""
                ownerId = nil
            }
            running = writer
            return saved
        }
    }

    /// One came back, which goes on with the message itself.
    func goOn(_ writer: SupportWriter) {
        lock.withLock {
            running = writer
            if ownerId == ObjectIdentifier(writer) {
                saved = ""
                ownerId = nil
            }
        }
    }

    /// One stops, with the message it has. Where the other kind has opened
    /// before that, the message goes on to it at once: nothing else would
    /// fetch it.
    func keep(_ message: String, of writer: SupportWriter) {
        let next: SupportWriter? = lock.withLock {
            if let running, running !== writer, running.isForm != writer.isForm {
                return message.isEmpty ? nil : running
            }
            if running === writer {
                running = nil
            }
            saved = message
            ownerId = ObjectIdentifier(writer)
            return nil
        }
        next?.restore(message)
    }
}
