//
//  TakeoutController.swift
//  URnetwork
//
//  Account > Storage > Take everything out, over the sdk's
//  SidecarTakeoutViewController: a readable copy of what the person has, in a
//  folder that they choose.
//

import Foundation
import URnetworkSdk

struct TakeoutScreen: SidecarScreenValue {
    struct Part: Identifiable, Equatable {
        /// "files", "repositories", "mail", "logins", "sessions", "programs" or
        /// "settings"
        let id: String
        var count: Int64 = 0
        var byteCount: Int64 = 0
        /// the size is an estimate
        var isAbout = false
        var isDone = false
    }

    /// what isn't in the copy
    struct Left: Identifiable, Equatable {
        let id: String
        var count: Int64 = 0
    }

    /// What belongs in the copy and can't be read.
    struct Missing: Equatable {
        /// as a part's id
        let partId: String
        /// as the person knows it, "" for the whole part
        var name = ""
        /// about how much of it, 0 for not known
        var count: Int64 = 0
        var byteCount: Int64 = 0
    }

    struct Done: Equatable {
        var placeName = ""
        /// the whole path of the copy's folder on a Mac, "" on a phone
        var folder = ""
        var byteCount: Int64 = 0
        var unreadCount: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarTakeoutState*, "" for not known yet
    var stateId = ""
    var isPlanEnded = false
    var parts: [Part] = []
    var byteCount: Int64 = 0
    var isAbout = false
    var needByteCount: Int64 = 0
    /// -1 for not known
    var freeByteCount: Int64 = -1
    var hasRoom = false
    /// the folder that was picked is being looked at
    var isReadingPlace = false
    /// the folder that was picked, as the core knows it, "" for none
    var place = ""
    var offersLogins = false
    var hasLogins = false
    var left: [Left] = []
    /// what a copy made now goes without, or what the one that is done went
    /// without: the first ones, whole parts before the rest
    var missing: [Missing] = []
    /// of all of it
    var missingCount: Int64 = 0
    var asksDeviceUnlock = false
    /// what the person types on a computer that can't ask for its unlock, ""
    /// for nothing
    var askedWord = ""
    /// how large a ZIP file of it gets, 0 for a copy that is a folder
    var partByteCount: Int64 = 0
    var canBegin = false
    var canGoOn = false
    var canCancel = false
    /// "begin", "go_on" or "cancel", being done, "" for nothing
    var actId = ""
    var runningPartId = ""
    var doneByteCount: Int64 = 0
    var totalByteCount: Int64 = 0
    var done: Done?
    var errorId = ""
}

extension TakeoutScreen {
    enum Stage: Equatable {
        /// what there is, and the button that begins
        case ready
        case running
        case stopped
        case done
    }

    var stage: Stage {
        switch stateId {
        case SdkSidecarTakeoutStateRunning, SdkSidecarTakeoutStateWaiting: return .running
        case SdkSidecarTakeoutStateStopped: return .stopped
        case SdkSidecarTakeoutStateDone: return done == nil ? .ready : .done
        default: return .ready
        }
    }

    /// What follows once the person picked a folder.
    enum Picked: Equatable {
        /// it is still being looked at
        case waits
        case begins
        /// it doesn't do, and the page says why
        case refused
    }

    /// `path` is the picked folder's. What was said of another one before counts
    /// for nothing.
    func picked(_ path: String) -> Picked {
        guard place == path, !isReadingPlace else { return .waits }
        if canBegin {
            return .begins
        }
        return !errorId.isEmpty || (0 <= freeByteCount && !hasRoom) ? .refused : .waits
    }

    /// The folder is picked and only the word was missing, which a computer says
    /// once it was asked to begin: the folder isn't asked for again.
    var goesOnWithWord: Bool { !askedWord.isEmpty && !place.isEmpty && canBegin }

    /// A copy can end and not be whole. Then nothing says that it is ready.
    var isWhole: Bool { missingCount <= 0 && missing.isEmpty }

    /// How much of it is copied, nil while the whole isn't known.
    var share: Double? {
        0 < totalByteCount ? min(1, max(0, Double(doneByteCount) / Double(totalByteCount))) : nil
    }

    /// The copy's folder isn't there or is another one: only another choice
    /// helps.
    var needsFolder: Bool { errorId == "folder_gone" || errorId == "folder_other" }
}

/// Only the person's own tap begins a copy, or has one go on: no link, no
/// notification, no intent and no agent leads to either.
final class TakeoutController: SidecarScreenController {
    private let takeout: SdkSidecarTakeoutViewController
    private let source: SidecarSource

    init?(_ source: SidecarSource) {
        guard let takeout = source.sidecar.openTakeoutViewController(source.api) else { return nil }
        self.takeout = takeout
        self.source = source
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = takeout.add(TakeoutChanges(changed))
        return { sub?.close() }
    }

    func start() { takeout.start() }
    func stop() { takeout.stop() }
    func close() { takeout.close() }

    func read(after held: TakeoutScreen?) -> TakeoutScreen? {
        guard let snapshot = takeout.getSnapshot(), snapshot.version != held?.version else { return nil }
        TakeoutWatch.look(at: snapshot.stateId, in: .shared)
        return TakeoutScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    /// The page came into sight. The row that leads there doesn't count.
    func measure() { takeout.measure() }
    func retry() {
        takeout.refresh()
        takeout.measure()
    }
    func setLogins(_ isOn: Bool) { takeout.setLogins(isOn) }
    /// This device has no unlock to ask for: the core asks for a word instead,
    /// and leaves the logins out.
    func cannotUnlock() { takeout.cannotUnlock() }
    /// Answers how the snapshot names the folder.
    func choose(_ folder: URL) -> String {
        let place = TakeoutFolder.shared.offer(folder)
        takeout.choosePlace(place.path, name: place.name)
        return place.path
    }
    func begin(word: String) {
        TakeoutWatch.shared.follow(source)
        takeout.begin(word)
    }
    func goOn(word: String) { goOn(at: TakeoutFolder.shared.reopen(), word) }
    func goOn(in folder: URL, word: String) { goOn(at: TakeoutFolder.shared.offer(folder), word) }
    private func goOn(at place: TakeoutFolder.Place, _ word: String) {
        TakeoutWatch.shared.follow(source)
        takeout.go(on: place.path, name: place.name, word: word)
    }
    func cancel() { takeout.cancel() }
    /// A new copy: the folder of the last one stays as it is.
    func startOver() {
        TakeoutWatch.shared.forget()
        takeout.clearStopped()
        takeout.measure()
    }
    func putAway() {
        TakeoutWatch.shared.forget()
        takeout.clearDone()
        takeout.measure()
    }
}

/// Follows a copy to its end, whichever page is open meanwhile: the app can
/// open the copy's folder again for as long as the copy needs that, and no
/// longer.
final class TakeoutWatch {
    static let shared = TakeoutWatch()

    // on the main thread alone
    private var takeout: SdkSidecarTakeoutViewController?
    private var sub: SdkSubProtocol?

    /// Called as the person begins a copy, or has one go on.
    func follow(_ source: SidecarSource) {
        end()
        guard let takeout = source.sidecar.openTakeoutViewController(source.api) else { return }
        self.takeout = takeout
        sub = takeout.add(TakeoutChanges { [weak self, weak takeout] in
            DispatchQueue.main.async {
                guard let self, let takeout, self.takeout === takeout else { return }
                if Self.look(at: takeout.getSnapshot()?.stateId ?? "", in: .shared) {
                    self.end()
                }
            }
        })
        takeout.start()
    }

    /// Whether the copy is over.
    @discardableResult
    static func look(at stateId: String, in folder: TakeoutFolder) -> Bool {
        switch stateId {
        case SdkSidecarTakeoutStateRunning, SdkSidecarTakeoutStateWaiting:
            folder.accept()
        case SdkSidecarTakeoutStateDone:
            folder.settle()
            return true
        default:
            // one that stopped needs its folder to go on
            break
        }
        return false
    }

    /// Another Sidecar is open, as after the app was closed while a copy had its
    /// folder: the copy can end before anybody opens its page.
    func followKept(_ source: SidecarSource) {
        if TakeoutFolder.shared.isKept {
            follow(source)
        }
    }

    /// The copy is given up or put away, or the person has left: it isn't followed
    /// any more, and nothing leads into its folder.
    func forget() {
        end()
        TakeoutFolder.shared.forget()
    }

    private func end() {
        sub?.close()
        sub = nil
        takeout?.close()
        takeout = nil
    }
}

/// The controller's listener, on an sdk thread.
private final class TakeoutChanges: NSObject, SdkSidecarTakeoutListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func takeoutChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension TakeoutScreen {
    init(_ snapshot: SdkSidecarTakeoutSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        stateId = snapshot.stateId
        isPlanEnded = snapshot.readOnly
        parts = sidecarValues(snapshot.parts?.len(), { snapshot.parts?.get($0) }) {
            Part(id: $0.partId, count: $0.count, byteCount: $0.byteCount, isAbout: $0.about, isDone: $0.done)
        }
        byteCount = snapshot.byteCount
        isAbout = snapshot.about
        needByteCount = snapshot.needByteCount
        freeByteCount = snapshot.freeByteCount
        hasRoom = snapshot.hasRoom
        isReadingPlace = snapshot.readingPlace
        place = snapshot.place
        offersLogins = snapshot.canLogins
        hasLogins = snapshot.logins
        left = sidecarValues(snapshot.left?.len(), { snapshot.left?.get($0) }) { Left(id: $0.leftId, count: $0.count) }
        missing = sidecarValues(snapshot.missing?.len(), { snapshot.missing?.get($0) }) {
            Missing(partId: $0.partId, name: $0.name, count: $0.count, byteCount: $0.byteCount)
        }
        missingCount = snapshot.missingCount
        asksDeviceUnlock = snapshot.asksDeviceUnlock
        askedWord = snapshot.asksWord
        partByteCount = snapshot.partByteCount
        canBegin = snapshot.canBegin
        canGoOn = snapshot.canGoOn
        canCancel = snapshot.canCancel
        actId = snapshot.actId
        runningPartId = snapshot.runningPartId
        doneByteCount = snapshot.doneByteCount
        totalByteCount = snapshot.totalByteCount
        done = snapshot.done.map {
            Done(placeName: $0.placeName, folder: $0.folder, byteCount: $0.byteCount, unreadCount: $0.unreadCount)
        }
        errorId = snapshot.errorId
    }
}
