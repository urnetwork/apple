//
//  PickedFolder.swift
//  URnetwork
//
//  A folder of the person's that the sidecar reads: an export that is restored,
//  or one whose files come back into a storage.
//

import Foundation

/// The system lets this app into a folder of the person's only while it says
/// that it uses it, and the reading goes on after its page closes: the folder
/// stays in use until no controller reads it any more, or another is picked.
///
/// A controller counts from the first time it says that it reads. One that only
/// just opened doesn't know yet of a reading that runs, and the set-up page's
/// never reads: neither may take the folder from the one that does.
final class PickedFolder {
    /// "Restore from an export"
    static let restore = PickedFolder()
    /// "Bring files back"
    static let bringBack = PickedFolder()

    private let lock = NSLock()
    private var held: URL?
    private var readers: Set<ObjectIdentifier> = []

    func hold(_ folder: URL) {
        let isHeld = folder.startAccessingSecurityScopedResource()
        lock.withLock {
            held?.stopAccessingSecurityScopedResource()
            held = isHeld ? folder : nil
            readers = []
        }
    }

    func follow(_ reader: AnyObject, isRead: Bool) {
        if isRead {
            lock.withLock { _ = readers.insert(ObjectIdentifier(reader)) }
        } else {
            leave(reader, isStillRead: false)
        }
    }

    /// The reader's page is gone, or its folder is read. `isStillRead` for a
    /// reading that goes on, whose end the next page sees.
    func leave(_ reader: AnyObject, isStillRead: Bool) {
        lock.withLock {
            guard readers.remove(ObjectIdentifier(reader)) != nil, readers.isEmpty, !isStillRead else { return }
            held?.stopAccessingSecurityScopedResource()
            held = nil
        }
    }
}
