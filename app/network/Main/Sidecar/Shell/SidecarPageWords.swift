//
//  SidecarPageWords.swift
//  URnetwork
//
//  What the pages under Account say alike: a read's states, when a thing was,
//  and names and ids inside a sentence.
//

import Foundation
import URnetworkSdk

extension KitReadWords {
    /// A page's read. Where its controller says no more, a thing that isn't
    /// there right now says just that.
    static func page(
        empty: String,
        failed: String,
        unavailable: String? = nil,
        notAllowed: String? = nil,
        emptyAction: KitAction? = nil
    ) -> KitReadWords {
        KitReadWords(
            empty: empty,
            failed: failed,
            unavailable: unavailable ?? sidecarText("sidecar_state_unavailable"),
            notAllowed: notAllowed ?? failed,
            stale: sidecarStale,
            emptyAction: emptyAction
        )
    }
}

/// The program that the app works with on a Mac doesn't know what the page asks:
/// it is older, and only its update helps. Nil for every other reason. Never said
/// to be still to come.
func sidecarOlderUr(_ errorId: String) -> String? {
    errorId == SdkSidecarViewUpdateRequired ? sidecarText("ur_older_than_app") : nil
}

/// "Offline · Updated 3 hr. ago": why what is shown is old, and when it is
/// from.
func sidecarStale(_ shown: KitShown) -> String {
    let updated = shown.updatedAt.map { at -> String in
        let when = sidecarWhen(at)
        return String(localized: "Updated \(when)")
    }
    return KitRules.facts([shown.stale == .offline ? String(localized: "Offline") : nil, updated])
        ?? sidecarText("sidecar_state_unavailable")
}

/// When a thing was or will be: "9 min. ago", and its date once that is over a
/// week away.
func sidecarWhen(_ at: Date, now: Date = Date()) -> String {
    let week: TimeInterval = 7 * 24 * 60 * 60
    guard abs(at.timeIntervalSince(now)) < week else {
        return at.formatted(date: .abbreviated, time: .omitted)
    }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    formatter.dateTimeStyle = .named
    return formatter.localizedString(for: at, relativeTo: now)
}

/// An address, a domain or an id beside words of another script: read left to
/// right in every language. The marks go in only where the page reads right to
/// left, so elsewhere a copy of it is the id alone.
func sidecarAddress(_ text: String) -> String {
    KitRules.isRightToLeft ? "\u{2066}\(text)\u{2069}" : text
}

/// A name someone chose, inside a sentence: it keeps its own direction and
/// moves nothing around it.
func sidecarName(_ name: String) -> String {
    "\u{2068}\(name)\u{2069}"
}
