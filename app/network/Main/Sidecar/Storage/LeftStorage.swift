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
    /// the recovery code can still open it
    var canUse = false
    /// nobody but its own person deletes one, once they sign in here again
    var canDelete = false
    var isDeleting = false
    /// the last try to delete it failed, and it is still here
    var isFailed = false

    /// Another person left it here.
    var isTheirs: Bool { reasonId == SdkSidecarKeptStorageLeftSignedIn }

    /// It is this device's from before it started over.
    var isOldDevices: Bool { reasonId == SdkSidecarKeptStorageStartOver }

    var title: String {
        isOldDevices ? sidecarText("storage_old_row") : sidecarText("storage_left_row")
    }

    /// Under its name.
    var line: String? {
        KitRules.facts([
            lastUsedAt.map { String(format: String(localized: "Last used %@"), Self.day($0)) } ?? leftAt.map(Self.day),
            0 < byteCount ? sidecarSize(byteCount) : nil,
            isFailed ? sidecarText("storage_act_refused") : nil,
        ])
    }

    /// Under the question whether to delete it.
    var whatGoes: String {
        [
            isOldDevices ? sidecarText("storage_old_delete_body") : sidecarText("storage_left_delete_body"),
            canUse ? sidecarText("storage_old_delete_final") : nil,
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
        own.contains { $0.isOldDevices && $0.canDelete } ? sidecarText("storage_start_own") : nil
    }
}
