//
//  MailAllowedController.swift
//  URnetwork
//
//  The domains that mail goes to from this device although their mail server
//  can't be authenticated: which there are, until when, and the person's choice
//  to add or to end one (sdk, sidecar_mail_allowed_view_controller.go). Whom
//  the person writes to is theirs: no domain is ever logged.
//

import Foundation
import URnetworkSdk

struct MailAllowedScreen: SidecarScreenValue {
    struct Domain: Identifiable {
        let domain: String
        var isAllowed = false
        /// nil for one that only the person ends, which `ur` alone can make
        var endsAt: Date?
        var canAllow = false
        var canEnd = false
        /// what became of the last act on it
        var task = BurnerTask()
        var id: String { domain }

        func names(_ domain: String) -> Bool {
            self.domain.caseInsensitiveCompare(domain) == .orderedSame
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// those that are allowed
    var domains: [Domain] = []
    /// the one that the person is asked about, allowed or not
    var asked: Domain?

    /// Mail goes there now, as far as this page knows.
    func allows(_ domain: String) -> Bool {
        domains.contains { $0.isAllowed && $0.names(domain) }
    }
}

final class MailAllowedController: SidecarScreenController {
    /// The person's choice of how long, the shortest first. There is none
    /// without an end.
    static let days: [Int64] = [SdkSidecarMailAllowDay, SdkSidecarMailAllowWeek, SdkSidecarMailAllowMonth]
        .map { Int64($0) }
    static let markedDays = Int64(SdkSidecarMailAllowWeek)

    private let allowed: SdkSidecarMailAllowedViewController

    init?(_ source: SidecarSource) {
        guard let allowed = source.sidecar.openMailAllowedViewController(source.api) else { return nil }
        self.allowed = allowed
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = allowed.add(MailAllowedChanged(changed))
        return { sub?.close() }
    }

    func start() { allowed.start() }
    func stop() { allowed.stop() }
    func close() { allowed.close() }

    func read(after held: MailAllowedScreen?) -> MailAllowedScreen? {
        allowed.getSnapshotSince(held?.version ?? 0).map(MailAllowedScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func retry() { allowed.refresh() }
    func ask(_ domain: String) { allowed.showDomain(domain) }
    /// When a choice for so many days ends, if it is made now.
    func end(ofDays days: Int64) -> Date? { sidecarDate(millis: allowed.endMillis(Int(days))) }
    /// It waits for the person's approval. After that the same press, with the
    /// same days, makes it.
    func allow(_ domain: String, days: Int64) { allowed.allow(domain, days: Int(days)) }
    /// Takes a right away, so nothing asks first.
    func end(_ domain: String) { allowed.end(domain) }
}

extension MailAllowedScreen {
    init(_ snapshot: SdkSidecarMailAllowedSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        domains = burnerValues(snapshot.domains?.len()) { snapshot.domains?.get($0).map(Domain.init) }
        asked = snapshot.shown.map(Domain.init)
    }
}

private extension MailAllowedScreen.Domain {
    init(_ domain: SdkSidecarMailAllowedDomain) {
        self.domain = domain.domain
        isAllowed = domain.allowed
        endsAt = sidecarDate(millis: domain.endMillis)
        canAllow = domain.canAllow
        canEnd = domain.canEnd
        task = BurnerTask(domain.task)
    }
}

/// How the sdk calls back, on a thread of its own.
private final class MailAllowedChanged: NSObject, SdkSidecarMailAllowedListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func mailAllowedChanged() { changed() }
}
