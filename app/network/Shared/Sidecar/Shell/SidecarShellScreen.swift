//
//  SidecarShellScreen.swift
//  URnetwork
//
//  The shell as the sdk's controller says it, in plain values: the tabs, the
//  rows Settings gains, each area's state and the migration bar. Account's
//  list has a controller of its own (SidecarAccountList).
//  The rules are the controller's (sidecar_shell_rules.go).
//

import Foundation

struct SidecarShellScreen: SidecarScreenValue, Equatable {

    /// One tab and its badge.
    struct Tab: Equatable, Identifiable {
        let id: MainNavigationTab
        /// the first screen it draws, an SdkSidecarShellScreen… name
        var screenId: String
        /// "3" or "99+"; nil without one
        var badge: String?
        /// an agent works on one of the person's devices (Bot), or mail moves
        /// on this one (Burner)
        var isWorking = false
        /// an agent on one of the person's devices waits for them (Bot): a dot
        /// on the icon, which has no number
        var needsYou = false

        /// What the bar's own badge shows. Without a letter it is a dot.
        var barBadge: String? { badge ?? (needsYou ? " " : nil) }
    }

    /// One row the sidecar adds to Settings, an SdkSidecarShellRow… name.
    struct Row: Equatable, Identifiable {
        let id: String
        /// this build has the row's screen
        var isEnabled = true
        /// why its area is not open, as the core says it; "" where it is, or
        /// is not known
        var reasonId = ""
    }

    /// The rows under one title, an SdkSidecarShellGroup… name; "" for rows
    /// without one.
    struct Group: Equatable, Identifiable {
        let id: String
        var rows: [Row]
    }

    struct Area: Equatable {
        /// an SdkSidecarShellArea… name
        var stateId: String
        var reasonId = ""
    }

    var version: Int64
    /// the sidecar's tabs show, and the host may run a Sidecar
    var isOpen = false
    var tabs: [Tab]
    var settingsGroups: [Group] = []
    /// by the area's name; none while they are not known
    var areas: [String: Area] = [:]
    /// nil without one
    var bar: SidecarMigrationBar?
    /// nil without one, and while it is not known
    var warning: SidecarShellWarning?
    /// the network uses something that this version of the app doesn't know
    var updateRequired = false
    /// the network has as many devices connected as its plan allows, so this
    /// one isn't
    var deviceLimit: LimitLine?
    /// this device has a storage of its own beside its network's, and the page
    /// that brings it in opens by itself. The sdk remembers that it did
    var opensStorageJoin = false

    /// The shipped app: what shows until the controller first answers, and
    /// where a network has no sidecar.
    static let closed = SidecarShellScreen(
        version: 0,
        tabs: [.connect, .account, .leaderboard, .support].map { Tab(id: $0, screenId: $0.rawValue) }
    )

    func has(_ tab: MainNavigationTab) -> Bool {
        tabs.contains { $0.id == tab }
    }

    /// The badge's text for a count, with a plus where there are more.
    static func badge(count: Int64, over: Bool, locale: Locale = .current) -> String {
        count.formatted(.number.locale(locale)) + (over ? "+" : "")
    }
}

/// What is lost with this device alone, an SdkSidecarShellWarning… name.
enum SidecarShellWarning: String {
    /// nothing else lets the person into Burner and Bot: a recovery code would
    case onlyDevice = "only_device"
    /// their mail and sessions are here alone (the free plan), and nothing
    /// brings them back
    case onlyStore = "only_store"
    /// an enclave has the storage, and this is the last device that can unlock
    /// it: a second one would help, and a recovery code wouldn't
    case onlyEnclave = "only_enclave"
}

/// The migration bar's one line above every tab (DESIGN-UI ST1).
struct SidecarMigrationBar: Equatable {
    /// a kind of the sdk's storage bar
    enum Kind: String {
        case waiting
        /// how much isn't in the storage, and not whose or where
        case outside
        case moving
        case skipped
        case countdown
        /// a countdown whose holder isn't known
        case ends
        /// the plan has ended, and our servers delete the files soon
        case planEnd = "plan_end"
        /// the plan keeps storage with our servers, and a device still has it
        case offer
    }

    /// what its button does, an SdkSidecarShellBarAction… name
    enum Action: String {
        case move
        case open
        case review
    }

    var kind: Kind
    var repoCount: Int64 = 0
    var byteCount: Int64 = 0
    var movedByteCount: Int64 = 0
    var holderName = ""
    var destinationName = ""
    var skippedRepoNames: [String] = []
    /// until a countdown's or a grace's end, 1 at the least; 0 for none
    var daysLeft: Int64 = 0
    /// what a plan's end says, a title and a sentence, and an offer, a sentence
    var lines: [StorageLine] = []
    var action: Action?
    /// the screen its button opens
    var screenId = ""
}

/// Where a link lands: a tab, and the screens put on it in order.
struct SidecarShellLanding: Equatable {
    /// nil keeps the selected tab
    var tab: MainNavigationTab?
    /// reached as a tap on the tab reaches it, so Connect's drawer folds
    var isTap = false
    /// SdkSidecarShellScreen… names
    var screenIds: [String] = []
    /// what the last screen opens at, such as an approval's id; "" for none
    var itemId = ""
    /// where the last screen already shows, at the same item, it stays
    var isOnce = false
}

/// What a tap on a tab does, as the sdk's shell says it (SdkSidecarShellTap…).
enum SidecarTabTap: String {
    case open
    /// the tab shows, over its first screen: back to that
    case popToHome = "pop_to_root"
    /// Connect shows, at its first screen: its drawer folds
    case foldDrawer = "fold_drawer"
    case none
}
