//
//  GitController.swift
//  URnetwork
//
//  Git outside URnetwork (DESIGN-UI T78 to T84), over the sdk's
//  SidecarGitViewController, which decides what an address is, what is asked
//  in which order and what a refusal is. A private key goes into it and never
//  comes out: what is held here has the public half.
//

import Foundation
import URnetworkSdk

struct GitScreen: SidecarScreenValue {
    /// The name and address on the person's commits.
    struct Person: Equatable {
        var name = ""
        var email = ""
    }

    struct Fingerprint: Hashable {
        let typeName: String
        let text: String
    }

    struct Key: Identifiable {
        let id: String
        /// "" where the person gave none
        var name = ""
        /// this version can't read it: it can only be removed
        var isUnread = false
        /// the line to add at a host, no secret
        var publicLine = ""
        var fingerprint: Fingerprint?
        /// the person brought it
        var isBrought = false
        var savedAt: Date?
        /// this device has its copy
        var isHere = true
        /// devices that had it and are the person's no more, "" for one whose
        /// name isn't known
        var formerDeviceNames: [String] = []
        /// what stops opening without it
        var repositoryNames: [String] = []
    }

    struct Host: Identifiable {
        /// its name, with a port where its addresses have one
        let id: String
        /// it comes with the app and can't be removed
        var isKnown = false
        var keysPageUrl = ""
        var fingerprints: [Fingerprint] = []
        var confirmedAt: Date?
        /// only this device's own connection reaches it, and whether the
        /// person allowed that
        var needsOwnConnection = false
        var isOwnConnection = false
        var repositoryNames: [String] = []
    }

    struct Repository: Identifiable {
        /// its host and path
        let id: String
        var address = ""
        var hostName = ""
        var keyId = ""
        var keyName = ""
        var allowedAt: Date?
        /// why it doesn't open here, an SdkSidecarGitRefused*
        var blockedId = ""
        /// agents on the person's cloud computers may use it too
        var isForCloud = false
    }

    /// What adding a repository or a host waits for.
    struct Ask: Hashable {
        /// an SdkSidecarGitAsk*
        let id: String
        let hostName: String
        /// "" for the host alone
        var repositoryName = ""
        /// what the host shows, where that is to be compared
        var fingerprint: Fingerprint?
    }

    /// How the last act went.
    struct Notice {
        /// an SdkSidecarGitNotice*
        var id = ""
        var name = ""
        /// where a new key goes, "" where no host is named for it
        var hostName = ""
        /// an SdkSidecarGitRefused*
        var refusalId = ""
        /// what a changed host shows now
        var fingerprint: Fingerprint?

        /// A change was made, or there was none to make.
        var isDone: Bool { !id.isEmpty && !isRefused && id != SdkSidecarGitNoticeCheck }
        var isRefused: Bool { id == SdkSidecarGitNoticeRefused }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// why the page can't be read, an SdkSidecarGitRefused*
    var unreadId = ""
    /// why no agent can use a host outside URnetwork here now
    var offId = ""
    var canChange = false
    var person: Person?
    var suggested: Person?
    /// where the suggested address stands in Burner, an SdkSidecarGitAddress*
    var addressId = ""
    /// an SdkSidecarGitAskPerson*
    var askPersonId = ""
    var keys: [Key] = []
    var hosts: [Host] = []
    var repositories: [Repository] = []
    var unreadCount = 0
    /// what is on its way, an SdkSidecarGitAct*, and the row it is about
    var actId = ""
    var actKey = ""
    var ask: Ask?
    var notice = Notice()
    /// the key whose public half goes to a host now
    var newKey: Key?

    var isActing: Bool { !actId.isEmpty }
}

final class GitController: SidecarScreenController {
    private let git: SdkSidecarGitViewController

    init?(_ source: SidecarSource) {
        guard let git = source.sidecar.openGitViewController(source.api) else { return nil }
        self.git = git
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = git.add(GitChanges(changed))
        return { sub?.close() }
    }

    func start() { git.start() }
    func stop() { git.stop() }
    func close() { git.close() }

    func read(after held: GitScreen?) -> GitScreen? {
        sidecarRead(after: held, from: GitScreen(), since: git.getSnapshotSince) { next, snapshot in
            // its lists are short, so it comes whole each time
            next = GitScreen(snapshot)
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { git.refresh() }
    func setPerson(_ person: GitScreen.Person, makesAddress: Bool) {
        git.setPerson(person.name, email: person.email, makesAddress: makesAddress)
    }
    /// `replacing` is the key it takes the place of, "" for a further one.
    func makeKey(replacing keyId: String, name: String) { git.makeKey(keyId, name: name) }
    /// The controller overwrites both, so they are copies of the form's.
    func bringKey(replacing keyId: String, name: String, key: PrivateBytes, passphrase: PrivateBytes) {
        defer {
            key.clear()
            passphrase.clear()
        }
        git.bringKey(keyId, name: name, privateKey: key.data, passphrase: passphrase.data)
    }
    func remove(_ key: GitScreen.Key) { git.removeKey(key.id) }
    func addHost(_ text: String) { git.addHost(text) }
    func remove(_ host: GitScreen.Host) { git.removeHost(host.id) }
    /// Its key is the one that its host's others use, or the controller asks.
    func addRepository(_ text: String) { git.addRepository(text, key: "") }
    func set(_ repository: GitScreen.Repository, key: GitScreen.Key) {
        git.setRepositoryKey(repository.id, key: key.id)
    }
    func remove(_ repository: GitScreen.Repository) { git.removeRepository(repository.id) }
    /// Lets the person's agents on their cloud computers use it too, or not any
    /// more.
    func set(_ repository: GitScreen.Repository, isForCloud: Bool) {
        git.setRepositoryCloudComputers(repository.id, allowed: isForCloud)
    }
    func allowOwnConnection(_ ask: GitScreen.Ask) { git.allowOwnConnection(ask.hostName) }
    /// The one that was on the screen: another one that came since isn't
    /// agreed to.
    func confirm(_ fingerprint: GitScreen.Fingerprint) { git.confirmHost(fingerprint.text) }
    func choose(_ key: GitScreen.Key) { git.chooseKey(key.id) }
    func cancelAsk() { git.cancelAsk() }
    func dismissNotice() { git.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class GitChanges: NSObject, SdkSidecarGitViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func gitViewChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension GitScreen {
    init(_ snapshot: SdkSidecarGitSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        unreadId = snapshot.read?.errorId ?? ""
        offId = snapshot.offId
        canChange = snapshot.canChange
        person = snapshot.person.map { Person(name: $0.name, email: $0.email) }
        suggested = snapshot.suggested.map { Person(name: $0.name, email: $0.email) }
        addressId = snapshot.addressId
        askPersonId = snapshot.askPersonId
        keys = sidecarValues(snapshot.keys?.len(), { snapshot.keys?.get($0) }, Key.init)
        hosts = sidecarValues(snapshot.hosts?.len(), { snapshot.hosts?.get($0) }) {
            Host(
                id: $0.name, isKnown: $0.known, keysPageUrl: $0.keysPageUrl,
                fingerprints: Fingerprint.list($0.fingerprints), confirmedAt: sidecarDate(millis: $0.confirmedAtMillis),
                needsOwnConnection: $0.needsOwnConnection, isOwnConnection: $0.ownConnection,
                repositoryNames: $0.repositoryNames.map(sidecarStrings) ?? []
            )
        }
        repositories = sidecarValues(snapshot.repositories?.len(), { snapshot.repositories?.get($0) }) {
            Repository(
                id: $0.name, address: $0.address, hostName: $0.hostName, keyId: $0.keyKey, keyName: $0.keyName,
                allowedAt: sidecarDate(millis: $0.allowedAtMillis), blockedId: $0.blockedId,
                isForCloud: $0.cloudComputers
            )
        }
        unreadCount = snapshot.unreadCount
        actId = snapshot.actId
        actKey = snapshot.actKey
        ask = snapshot.ask.map {
            Ask(
                id: $0.id_, hostName: $0.hostName, repositoryName: $0.repositoryName,
                fingerprint: $0.fingerprint.map(Fingerprint.init)
            )
        }
        notice = Notice(
            id: snapshot.noticeId, name: snapshot.noticeName, hostName: snapshot.noticeHostName,
            refusalId: snapshot.refusalId, fingerprint: snapshot.noticeFingerprint.map(Fingerprint.init)
        )
        newKey = snapshot.newKey.map(Key.init)
    }
}

private extension GitScreen.Fingerprint {
    init(_ fingerprint: SdkSidecarGitFingerprint) {
        self.init(typeName: fingerprint.typeName, text: fingerprint.text)
    }

    static func list(_ list: SdkSidecarGitFingerprintList?) -> [GitScreen.Fingerprint] {
        sidecarValues(list?.len(), { list?.get($0) }) { GitScreen.Fingerprint($0) }
    }
}

private extension GitScreen.Key {
    init(_ key: SdkSidecarGitKey) {
        self.init(
            id: key.key, name: key.name, isUnread: key.unread, publicLine: key.publicLine,
            fingerprint: key.fingerprint.map(GitScreen.Fingerprint.init), isBrought: key.brought,
            savedAt: sidecarDate(millis: key.savedAtMillis), isHere: key.here,
            formerDeviceNames: key.formerDeviceNames.map(sidecarStrings) ?? [],
            repositoryNames: key.repositoryNames.map(sidecarStrings) ?? []
        )
    }
}
