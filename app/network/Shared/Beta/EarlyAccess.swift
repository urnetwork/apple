//
//  EarlyAccess.swift
//  URnetwork
//
//  The Burner and Bot beta's state for the signed-in account, as the plan
//  read carries it: `early_access.sidecar` on GET /subscription/balance
//  (the beta handoff's §4.1 "Plan field" and §5; mmm/SIDECAR-BETA.md §2
//  step 5 and §3 "Place in line"). The sdk parses it and keeps the beta
//  snapshot; this is that snapshot as the screens read it. The field is
//  absent while the program is absent or off on the server, and then the
//  beta shows nowhere (owner decision Q3: built dark).
//

import Foundation

/// Where the account stands. A left account has no row (leaving deletes it,
/// with no tombstone), so it reads as `notRequested`.
enum EarlyAccessMembership: Equatable {
    case notRequested
    case waitlisted
    case admitted
}

/// Why adding people is paused: one of the server's approved, translated
/// keys, never free text (spec §3 "The pause"; G13).
enum EarlyAccessPauseReason: String, Equatable, CaseIterable {
    case capacity
    case fixing
    case review

    /// A key this build does not know is no reason it may show.
    static func parse(_ key: String) -> EarlyAccessPauseReason? {
        EarlyAccessPauseReason(rawValue: key)
    }
}

/// The per-platform beta links. The server sends them only to admitted
/// accounts (Q1; spec §8 point 2): the TestFlight link never comes from
/// anywhere else, and nothing in the app spells it.
struct EarlyAccessLinks: Equatable {
    var testflight: URL? = nil
    var play: URL? = nil
    var desktop: URL? = nil

    static let none = EarlyAccessLinks()
}

/**
 * `early_access.sidecar`, read. Every count is the server's own, shown as it
 * comes: never rounded, padded or estimated (G3), and no countdown or date is
 * derived from them (G2).
 */
struct EarlyAccessState: Equatable {
    var membership: EarlyAccessMembership
    /// When the account asked; absent before it asked.
    var requestTime: Date? = nil
    /// 1 plus the waitlisted rows ahead, and the rows waitlisted: sent only
    /// while this account is waitlisted.
    var position: Int? = nil
    var waiting: Int? = nil
    /// Adding people is paused, and why (a key this build knows, or none).
    var paused: Bool = false
    var pauseReason: EarlyAccessPauseReason? = nil
    var links: EarlyAccessLinks = .none
    /// People admitted a day, for "How people get in". The plan field of the
    /// beta handoff's §4.1 does not carry it, so it is shown only when a
    /// later plan read does; the app never types the number itself.
    var dailyAdmit: Int? = nil
}

/// The program the app's beta belongs to (the plan field's key and the
/// routes' `program`).
enum EarlyAccessProgram {
    static let sidecar = "sidecar"
}
