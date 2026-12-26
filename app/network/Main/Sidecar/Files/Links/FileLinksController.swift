//
//  FileLinksController.swift
//  URnetwork
//
//  The links that people and devices of the network open a file by, as plain
//  values (sdk, sidecar_file_links_view_controller.go). A link is a secret: no
//  value here holds one, and the sheet that made it asks for it by itself.
//

import Foundation
import URnetworkSdk

struct FileLinksScreen: SidecarScreenValue {
    struct Link: Identifiable, Equatable {
        let id: String
        /// the file's
        let name: String
        /// nil for any number of times
        let usesLeft: Int?
        let endsAt: Date?
        /// it can be opened now
        let isServing: Bool
        /// it can only be ended
        let isUnread: Bool
        let isEnding: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarFileLinkWhile* value: what keeps a link working
    var whileId = ""
    var links: [Link] = []
    /// an SdkSidecarFileLinkError* value each, "" for none
    var endErrorId = ""

    /// an SdkSidecarFileLinkStep* value
    var makeStepId = ""
    var makeErrorId = ""
    /// of the link that was made, 0 for any number of times
    var madeUseCount = 0
    var madeEndsAt: Date?

    /// an SdkSidecarFileLinkStep* value
    var openStepId = ""
    var openErrorId = ""
    var openByteCount: Int64 = 0
    /// 0 until it is known
    var openTotalByteCount: Int64 = 0

    /// The link that was made is shown only now.
    var holdsOnceGiven: Bool { makeStepId == SdkSidecarFileLinkStepDone }
}

final class FileLinksController: SidecarScreenController {
    private let links: SdkSidecarFileLinksViewController

    init?(_ source: SidecarSource) {
        guard let links = source.sidecar.openFileLinksViewController(source.api) else { return nil }
        self.links = links
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = links.add(FileLinksChanges(changed))
        return { sub?.close() }
    }

    func start() { links.start() }
    func stop() { links.stop() }
    func close() { links.close() }

    func read(after held: FileLinksScreen?) -> FileLinksScreen? {
        guard let snapshot = links.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = FileLinksScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.whileId = snapshot.whileId
        next.links = burnerValues(snapshot.links?.len()) { index in
            snapshot.links?.get(index).map {
                .init(
                    id: $0.id_, name: $0.name, usesLeft: $0.useLeftCount < 0 ? nil : Int($0.useLeftCount),
                    endsAt: sidecarDate(millis: $0.endsAtMillis), isServing: $0.serving, isUnread: $0.unread,
                    isEnding: $0.ending
                )
            }
        }
        next.endErrorId = snapshot.endErrorId
        next.makeStepId = snapshot.makeStepId
        next.makeErrorId = snapshot.makeErrorId
        next.madeUseCount = Int(snapshot.madeUseCount)
        next.madeEndsAt = sidecarDate(millis: snapshot.madeEndsAtMillis)
        next.openStepId = snapshot.openStepId
        next.openErrorId = snapshot.openErrorId
        next.openByteCount = snapshot.openByteCount
        next.openTotalByteCount = snapshot.openTotalByteCount
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { links.refresh() }
    func end(_ link: FileLinksScreen.Link) { links.endLink(link.id) }

    /// Only the person's own tap leads here. The core reads `file`, which is a
    /// copy of this app's, until the step is done.
    func make(of file: URL, name: String, useCount: Int64, millis: Int64) {
        links.makeLink(file.path, name: name, useCount: useCount, expiresMillis: millis)
    }
    /// The link, whole, to copy or to send and for nothing else; "" for none.
    func madeLink() -> String { links.getMadeLink() }
    func closeMade() { links.closeMade() }

    /// Goes on where an earlier try of the same link stopped.
    func open(_ link: String, into file: URL) { links.openLink(link, path: file.path) }
    func closeOpened() { links.closeOpened() }

    /// Whether the text that a person pasted is a link of this kind.
    static func isLink(_ text: String) -> Bool { SdkSidecarIsFileLink(text) }
}

/// On an sdk thread.
private final class FileLinksChanges: NSObject, SdkSidecarFileLinksViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func fileLinksViewChanged() { changed() }
}
