//
//  NetworkMenuRows.swift
//  URnetwork
//
//  The rows of the network in the menu bar extra's menu, as the sdk orders
//  them (network_menu_rows.go; sidecar DESIGN-UI.md D1 to D4): what each says,
//  what a click copies, and which page of the app it opens. The sdk gives ids,
//  names and counts; the words are here. The menu itself acts on nothing.
//

import Foundation
import URnetworkSdk

/// One row of the menu.
struct NetworkMenuRow: Identifiable, Equatable {
    enum Kind: Equatable {
        /// says something: a click does nothing
        case label
        case copy(String)
        case open(SidecarPlace)
        case separator
    }

    /// the sdk's key: the same only while a click means the same
    let id: String
    /// an SdkNetworkMenuSection*
    let sectionId: String
    let kind: Kind
    /// "" for a separator
    let label: String

    /// Nil for a line that this build has no words for.
    init?(_ row: SdkNetworkMenuRow) {
        id = row.key
        sectionId = row.sectionId
        guard row.kindId != SdkNetworkMenuRowSeparator else {
            kind = .separator
            label = ""
            return
        }
        guard let words = NetworkMenuWords.label(row) else { return nil }
        label = words
        switch row.kindId {
        case SdkNetworkMenuRowCopy where !row.copyText.isEmpty:
            kind = .copy(row.copyText)
        case SdkNetworkMenuRowOpen:
            kind = NetworkMenuWords.place(row.screenId, targetId: row.targetId).map(Kind.open) ?? .label
        default:
            kind = .label
        }
    }
}

enum NetworkMenuWords {
    static func label(_ row: SdkNetworkMenuRow) -> String? {
        switch row.lineId {
        case SdkNetworkMenuLineSync:
            return StorageWords.sync(.init(isOffline: row.offline, holderName: row.holderId, queuedCount: row.count))
        case SdkNetworkMenuLineThisDevice: return badged(String(localized: "This device"), row)
        case SdkNetworkMenuLineGroup: return badged(row.name, row)
        case SdkNetworkMenuLineDevice:
            return KitRules.facts([
                row.detail.isEmpty ? row.name : "\(row.name) — \(row.detail)",
                row.paired ? sidecarText("network_menu_paired") : nil,
            ])
        case SdkNetworkMenuLineOffline: return String(localized: "Offline")
        case SdkNetworkMenuLineMore: return String(localized: "\(Int(row.count)) more")
        case SdkNetworkMenuLineLoading: return String(localized: "Loading...")
        case SdkNetworkMenuLineNone: return String(localized: "None")
        case SdkNetworkMenuLineSignInRequired: return String(localized: "Sign in again to manage devices.")
        case SdkNetworkMenuLineDevicesFailed: return String(localized: "Couldn't load your devices.")
        case SdkNetworkMenuLinePairDevice: return sidecarText("network_menu_pair_device")
        case SdkNetworkMenuLineReviewInApp: return String(localized: "Review in app")
        case SdkNetworkMenuLineListener:
            return badged(row.detail.isEmpty ? row.name : "\(row.name) (\(row.detail))", row)
        case SdkNetworkMenuLineProgram: return row.program.map(program)
        case SdkNetworkMenuLineProgramsEmpty: return sidecarText("network_menu_programs_empty")
        case SdkNetworkMenuLineProgramsFailed: return sidecarText("programs_failed")
        default:
            return row.sectionId == SdkNetworkMenuSectionLeftOpen ? leftOpen(row) : nil
        }
    }

    /// Left open's row. That nothing is left behind only where the sdk says so,
    /// since the person may wipe the device on it (owner decision 1273): a line
    /// that this build doesn't know says the page's name alone.
    private static func leftOpen(_ row: SdkNetworkMenuRow) -> String {
        let title = sidecarText("bot_thr_title")
        switch row.lineId {
        case SdkNetworkMenuLineLeftOpen:
            var counts = BotLeftOpenCounts()
            counts.shown = KitShown(body: .content)
            counts.questionCount = Int(row.questionCount)
            counts.workCount = Int(row.workCount)
            counts.problemCount = Int(row.problemCount)
            counts.openCount = counts.questionCount + counts.workCount + counts.problemCount
            let words = KitRules.facts([BotRunWords.kept(row.keptId), BotRunWords.leftOpen(counts)?.parts]) ?? title
            // a menu's row has no colour of its own
            return row.amber ? "🟠 " + words : words
        case SdkNetworkMenuLineLeftOpenKept: return sidecarText("kept_title")
        case SdkNetworkMenuLineLeftOpenKeptUnread: return sidecarText("bot_thr_kept_unread")
        case SdkNetworkMenuLineLeftOpenNone: return sidecarText("bot_thr_zero")
        case SdkNetworkMenuLineLeftOpenLoading:
            return KitRules.facts([title, String(localized: "Loading...")]) ?? title
        case SdkNetworkMenuLineLeftOpenUnavailable:
            return KitRules.facts([title, sidecarText("bot_thr_unavailable")]) ?? title
        default: return title
        }
    }

    /// "● name — 12 of 20 · about 10 min left · Needs you", and without a plan
    /// "● name — 12 files read · 3 written": a menu shows text, so the dot is
    /// one that is told without its colour.
    static func program(_ program: SdkNetworkMenuProgram) -> String {
        let status = SdkSidecarWorkStatus()
        status.state = SdkSidecarWorkRun
        status.kind = program.progressKind
        status.finished = program.progressFinished
        status.total = program.progressTotal
        status.failed = program.progressFailed
        status.unit = program.progressUnit
        status.outcome = program.ended
        if program.progressKind == SdkSidecarWorkKindNoGoal {
            // there it counts the agents that run
            status.hasAgentsRunning = true
            status.agentsRunning = program.progressOpen
            status.counts = program.counts
        } else {
            status.hasOpen = true
            status.open = program.progressOpen
        }
        status.hasDone24h = program.hasProgressDone24h
        status.done24h = Int64(program.progressDone24h)
        status.timeLeftSeconds = program.hasTimeLeft ? program.timeLeftSeconds : 0
        let words = KitRules.facts([
            BotWorkWords.progress(BotWorkStatus(status)),
            0 < program.needsYouCount ? sidecarText("programs_group_needs_you") : nil,
        ])
        return "\(dot(program.busy)) \(program.name)" + (words.map { " — \($0)" } ?? "")
    }

    private static func dot(_ busy: String) -> String {
        switch busy {
        case SdkSidecarWorkActivityWorking: return "●"
        case SdkSidecarWorkActivityWaiting: return "◐"
        case SdkSidecarWorkActivityIdle: return "○"
        default: return "◌"
        }
    }

    /// The badge follows where the row isn't plainly reachable:
    /// "192.0.2.20:5432 (postgres) · Blocked · <rule>".
    private static func badged(_ words: String, _ row: SdkNetworkMenuRow) -> String {
        guard let badge = badge(row.badgeId) else { return words }
        return KitRules.facts([words, badge, row.rule]) ?? words
    }

    /// The words of sidecar's badges. Nil for plainly reachable, and for a
    /// badge this build doesn't know.
    static func badge(_ badge: String) -> String? {
        switch badge {
        case SdkNetworkMenuBadgeBlocked: return String(localized: "Blocked")
        case SdkNetworkMenuBadgeSharedPort: return String(localized: "Shared port")
        case SdkNetworkMenuBadgeNotFromHere: return String(localized: "Not from here")
        case SdkNetworkMenuBadgeNoAddress: return String(localized: "No address")
        case SdkNetworkMenuBadgeWaiting: return String(localized: "Waiting")
        case SdkNetworkMenuBadgeOffline: return String(localized: "Offline")
        default: return nil
        }
    }

    /// The page that a row opens, nil for one that this build doesn't have.
    static func place(_ screenId: String, targetId: String) -> SidecarPlace? {
        switch screenId {
        case SdkNetworkMenuScreenBridge: return .account([.sidecar(.bridge(.home))])
        case SdkNetworkMenuScreenStorage: return .account([.sidecar(.storage(.home))])
        case SdkNetworkMenuScreenPairedDevices:
            return .account([.sidecar(.storage(.home)), .sidecar(.storage(.pairing))])
        case SdkNetworkMenuScreenPrograms: return .bot([.programs])
        case SdkNetworkMenuScreenProgram: return .bot([.programs, .programPage(.program(targetId))])
        case SdkNetworkMenuScreenThreads: return .bot([.everythingLeftOpen])
        default: return nil
        }
    }
}
