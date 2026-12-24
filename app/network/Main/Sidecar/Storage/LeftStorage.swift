//
//  LeftStorage.swift
//  URnetwork
//
//  A storage that an earlier sign-out left on this device, since nobody could
//  tell who uses it (owner decision 1187, D-UI-151), and what its row says. It
//  names nobody: whoever is signed in now may be somebody else.
//

import Foundation

struct LeftStorage: Identifiable, Equatable {
    /// names it for Delete; never shown
    let id: String
    /// when this device signed out of it
    var leftAt: Date?
    /// 0 where that isn't known
    var byteCount: Int64 = 0
    var isDeleting = false
    /// the last try to delete it failed, and it is still here
    var isFailed = false

    /// Under its name.
    var line: String? {
        KitRules.facts([
            leftAt?.formatted(date: .abbreviated, time: .omitted),
            0 < byteCount ? sidecarSize(byteCount) : nil,
            isFailed ? sidecarText("storage_act_refused") : nil,
        ])
    }
}

struct LeftStorageScreen: Equatable {
    var version: Int64 = 0
    /// the latest sign-out first; none on a device that kept none
    var rows: [LeftStorage] = []
}
