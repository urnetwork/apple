//
//  LeftStorage.swift
//  URnetwork
//
//  A storage on this device that isn't in use, and what its row says. An
//  earlier sign-out left it, since nobody could tell who uses it (owner
//  decision 1187, D-UI-151), it is the old device's from before this one
//  started over (1245), or somebody else who signed in here left it (1255). It
//  names nobody: whoever is signed in now may be somebody else.
//

import Foundation
import URnetworkSdk

struct LeftStorage: Identifiable, Equatable {
    /// names it for Delete; never shown
    let id: String
    /// an SdkSidecarKeptStorage* reason; one that is new reads as a sign-out's
    var reasonId = SdkSidecarKeptStorageSignOut
    /// when this device signed out of it or started over, nil for another
    /// person's
    var leftAt: Date?
    /// when another person's was used last, nil where that isn't known
    var lastUsedAt: Date?
    /// 0 where that isn't known
    var byteCount: Int64 = 0
    /// this device can go back to it, as the one that it was then
    var canUse = false
    var oldSidecarId = ""
    /// this device left it to go back to an older one, so it opens without a
    /// code or a passphrase
    var isSetAside = false
    /// nobody but its own person deletes one, once they sign in here again
    var canDelete = false
    var isDeleting = false
    /// why the last try to delete it changed nothing, "" for none
    var errorId = ""

    /// Another person left it here.
    var isTheirs: Bool { reasonId == SdkSidecarKeptStorageLeftSignedIn }

    /// It is this device's from before it started over.
    var isOldDevices: Bool { reasonId == SdkSidecarKeptStorageStartOver }

    /// The device that its row goes back to, nil where it leads nowhere.
    var goesBackTo: String? { canUse && !isDeleting && !oldSidecarId.isEmpty ? oldSidecarId : nil }

    var title: String {
        if isSetAside { return sidecarText("storage_aside_row") }
        return isOldDevices ? sidecarText("storage_old_row") : sidecarText("storage_left_row")
    }

    /// Under its name.
    var line: String? {
        KitRules.facts([
            lastUsedAt.map { String(format: String(localized: "Last used %@"), Self.day($0)) } ?? leftAt.map(Self.day),
            0 < byteCount ? sidecarSize(byteCount) : nil,
            error,
        ])
    }

    private var error: String? {
        switch errorId {
        case "": return nil
        case SdkSidecarKeptStorageShared: return sidecarText("storage_kept_shared")
        case SdkSidecarKeptStorageUnread: return sidecarText("storage_kept_unread")
        default: return sidecarText("storage_act_refused")
        }
    }

    /// Under the question whether to delete it.
    var whatGoes: String {
        [
            isSetAside
                ? sidecarText("storage_aside_delete_body", leftAt.map(Self.day) ?? "")
                : isOldDevices ? sidecarText("storage_old_delete_body") : sidecarText("storage_left_delete_body"),
            !canUse ? nil : isSetAside ? sidecarText("storage_aside_delete_final") : sidecarText("storage_old_delete_final"),
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

struct LeftStorageScreen: Equatable {
    var version: Int64 = 0
    /// the latest first, and other people's after this person's own; none on a
    /// device that kept none
    var rows: [LeftStorage] = []

    var own: [LeftStorage] { rows.filter { !$0.isTheirs } }
    var theirs: [LeftStorage] { rows.filter(\.isTheirs) }

    /// Why there are two storages here, where the old one can be deleted.
    var startedOwn: String? {
        own.contains { $0.isOldDevices && !$0.isSetAside && $0.canDelete } ? sidecarText("storage_start_own") : nil
    }
}
