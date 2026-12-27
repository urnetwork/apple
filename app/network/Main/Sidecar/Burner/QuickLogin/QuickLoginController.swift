//
//  QuickLoginController.swift
//  URnetwork
//
//  Find a login (the sdk's sidecar_quick_login_view_controller.go): the logins
//  that fit what is typed, and the one thing of a login that is copied. What is
//  searched, found or copied is never logged. A password and a code take this
//  Mac's unlock each time.
//

#if os(macOS)
import Foundation
import URnetworkSdk

struct QuickLoginScreen: SidecarScreenValue {
    struct Login: Identifiable, Equatable, CustomStringConvertible, CustomReflectable {
        let id: String
        let title: String
        var username = ""
        var site = ""
        var hasPassword = false
        var hasCode = false

        var description: String { "Login" }
        var customMirror: Mirror { Mirror(self, children: [:]) }

        /// What can be copied of it, in the order it is drawn in.
        var secrets: [String] {
            [
                username.isEmpty ? nil : SdkSidecarQuickUserName,
                hasPassword ? SdkSidecarMailSecretPassword : nil,
                hasCode ? SdkSidecarMailSecretCode : nil,
            ].compactMap { $0 }
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var logins: [Login] = []
    var hasMore = false
    /// the login that is being copied from, and what became of it
    var usedId = ""
    var task = BurnerTask()
    /// the number of an unlock that is asked for, 0 for none
    var unlock: Int64 = 0
}

/// What goes on the clipboard, once.
struct QuickLoginUse: CustomStringConvertible, CustomReflectable {
    let text: String
    let isSecret: Bool
    /// 0 for what stays
    let clearSeconds: Int

    var description: String { "QuickLoginUse" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

final class QuickLoginController: SidecarScreenController {
    private let logins: SdkSidecarQuickLoginViewController

    init?(_ source: SidecarSource) {
        guard let logins = source.sidecar.openQuickLoginViewController(source.api) else { return nil }
        self.logins = logins
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = logins.add(QuickLoginChanges(changed))
        return { sub?.close() }
    }

    func start() { logins.start() }
    func stop() { logins.stop() }
    func close() { logins.close() }

    func read(after held: QuickLoginScreen?) -> QuickLoginScreen? {
        logins.getSnapshotSince(held?.version ?? 0).map(QuickLoginScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func retry() { logins.refresh() }
    func search(_ query: String) { logins.setQuery(query) }
    /// `secret` is SdkSidecarQuickUserName, SdkSidecarMailSecretPassword or
    /// SdkSidecarMailSecretCode. A Mac's app copies alone: typing for the
    /// person would need the right to control the whole Mac.
    func copy(_ secret: String, of loginId: String) { logins.use(loginId, what: secret, how: SdkSidecarQuickCopy) }
    /// What came of the system's prompt for the unlock with this number.
    func unlocked(_ number: Int64, _ isUnlocked: Bool) { logins.unlocked(number, ok: isUnlocked) }

    /// What was asked for, once it is there. The sdk forgets it with this.
    func takeUse() -> QuickLoginUse? {
        guard let use = logins.takeUse() else { return nil }
        defer { use.forget() }
        return QuickLoginUse(text: use.text, isSecret: use.secret, clearSeconds: use.clearSeconds)
    }
}

extension QuickLoginScreen {
    init(_ snapshot: SdkSidecarQuickLoginSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        logins = sidecarValues(snapshot.logins?.len(), { snapshot.logins?.get($0) }) {
            Login(
                id: $0.entryId, title: $0.title, username: $0.username, site: $0.site,
                hasPassword: $0.hasPassword, hasCode: $0.hasCode
            )
        }
        hasMore = snapshot.more
        usedId = snapshot.entryId
        task = BurnerTask(snapshot.task)
        unlock = snapshot.unlock
    }
}

/// How the sdk calls back, on a thread of its own.
private final class QuickLoginChanges: NSObject, SdkSidecarQuickLoginListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func quickLoginChanged() { changed() }
}
#endif
